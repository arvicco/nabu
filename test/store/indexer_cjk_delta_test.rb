# frozen_string_literal: true

require "test_helper"
require "digest"

module Store
  # The cjk bigram lane at the DELTA grain: a sync whose load delta names
  # a handful of changed passages of a source already in the lane's built
  # scope rewrites exactly those rows of the lane — so a passage whose
  # language moved (the hyangchal restage: Literary Chinese → Old Korean,
  # text unchanged) answers a substring search under its new language at
  # once, not one rebuild later. The whole-slice refresh keeps the
  # rebuild cadence (no lane write), and a delta past the inline budget is
  # left to the next rebuild, announced — the lane is never rewritten
  # whole by a sync.
  class IndexerCjkDeltaTest < Minitest::Test
    include StoreTestDB

    Indexer = Nabu::Store::Indexer

    Spy = Struct.new(:stages) do
      def stage(label, **) = (self.stages ||= []) << label
      def load_tick(*) = nil
    end

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @src = Nabu::Store::Source.create(slug: "s", name: "s", adapter_class: "TestAdapter", license_class: "open")
      @doc = Nabu::Store::Document.create(source_id: @src.id, urn: "urn:s", title: "t", language: "lzh",
                                          content_sha256: "x", revision: 1, withdrawn: false)
      @song = passage("urn:s:1", "東京明期月良夜入伊遊行如可入良沙", 0)
      @prose = passage("urn:s:2", "時乘六龍以御天", 1)
      Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: %w[s])
    end

    def teardown
      @fulltext&.disconnect
    end

    # Distinct in its first 8 bytes (the sidecar grain), stored as text.
    def sha(seed) = Digest::SHA256.hexdigest(seed)

    def passage(urn, text, sequence, language: "lzh")
      Nabu::Store::Passage.create(document_id: @doc.id, urn: urn, sequence: sequence, language: language,
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "lzh"),
                                  content_sha_raw: sha(urn), revision: 1, withdrawn: false)
    end

    # The catalog side of a re-load that moved only the passage's language
    # (the content sha carries the language — Store::ContentHash.passage —
    # so the loader files it as an upsert).
    def restage!(passage, language)
      @catalog[:passages].where(id: passage.id)
                         .update(language: language, content_sha_raw: sha("#{passage.urn}:#{language}"))
      Nabu::Store::IndexDelta.new.tap { |delta| delta.upsert(passage.id, passage.urn) }
    end

    def lane_match(expression)
      @fulltext[Indexer::CJK_TABLE].where(Sequel.lit("passages_cjk MATCH ?", expression))
                                   .select_order_map(Sequel.lit("rowid"))
    end

    def under(language) = lane_match(%{"明期 期月" AND language : ("#{Indexer.language_token(language)}")})

    def refresh!(cjk_slugs: %w[s], **)
      Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "s", cjk_slugs: cjk_slugs, **)
    end

    def test_a_language_only_change_moves_the_row_in_the_bigram_lane
      assert_equal [@song.id], under("lzh"), "before: the song sits under Literary Chinese"
      assert_empty under("oko")

      refresh!(delta: restage!(@song, "oko"))

      assert_equal [@song.id], under("oko"), "after: under Old Korean"
      assert_empty under("lzh"), "…and no longer under Literary Chinese"
      assert_equal [@prose.id], lane_match('"六龍"'), "the untouched row stays"
    end

    def test_the_search_filters_the_moved_row_by_its_new_language
      refresh!(delta: restage!(@song, "oko"))
      search = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[urn:s:1], search.run("東京明期月良", lang: "oko").map(&:urn)
      assert_empty search.run("東京明期月良", lang: "lzh").map(&:urn)
    end

    def test_the_delta_writes_only_its_own_rows
      deleted = []
      original = Indexer.method(:delete_fts_rows_by_rowid)
      Indexer.define_singleton_method(:delete_fts_rows_by_rowid) do |ft, table, ids, **kw|
        deleted << [table, ids.to_a.sort] if table == Indexer::CJK_TABLE
        original.call(ft, table, ids, **kw)
      end
      begin
        refresh!(delta: restage!(@song, "oko"))
      ensure
        Indexer.define_singleton_method(:delete_fts_rows_by_rowid, original)
      end

      assert_equal [[Indexer::CJK_TABLE, [@song.id]]], deleted, "never the source's whole slice"
    end

    def test_added_and_withdrawn_passages_follow_the_delta
      added = passage("urn:s:3", "鄒牟王之創基也", 2)
      delta = Nabu::Store::IndexDelta.new
      delta.upsert(added.id, added.urn)
      @catalog[:passages].where(id: @prose.id).update(withdrawn: true)
      delta.remove(@prose.id, @prose.urn)

      refresh!(delta: delta)

      assert_equal [added.id], lane_match('"王之"')
      assert_empty lane_match('"六龍"'), "the withdrawn passage leaves the lane"
    end

    def test_the_whole_slice_refresh_keeps_the_rebuild_cadence
      restage!(@song, "oko")
      refresh!

      assert_equal [@song.id], under("lzh"), "no delta: the lane waits for the rebuild"
    end

    def test_a_delta_past_the_budget_is_left_to_the_rebuild_and_said_so
      spy = Spy.new
      refresh!(delta: restage!(@song, "oko"), cjk_delta_budget: 0, progress: spy)

      assert_equal [@song.id], under("lzh"), "over budget: no lane write"
      line = spy.stages.find { |label| label.start_with?("cjk bigram lane:") }
      refute_nil line, spy.stages.inspect
      assert_includes line, "left to the next rebuild"
    end

    def test_the_incremental_rebuild_switches_the_inline_write_off
      refresh!(delta: restage!(@song, "oko"), cjk_append: false)

      assert_equal [@song.id], under("lzh"), "the incremental rebuild's own lane refresh owns the lane"
    end

    # -- the document grain: re-deriving named documents' rows --------------
    # A catalog already restaged before the lane learned the delta grain:
    # a re-load finds nothing to change, and the sidecar diff agrees (the
    # main index holds the current sha). Indexer.document_delta names the
    # rows outright, so one refresh re-derives exactly those documents.

    def test_a_document_delta_repairs_a_lane_the_catalog_already_moved_past
      @catalog[:passages].where(id: @song.id).update(language: "oko", content_sha_raw: sha("moved"))
      # The main index caught up while the lane did not (the refresh as it
      # ran before the delta grain — the inline lane write switched off).
      refresh!(diff: true, cjk_append: false)
      assert_equal [@song.id], under("lzh")
      refresh!(diff: true) # a plain `index refresh`: the sidecar holds the current sha…
      assert_equal [@song.id], under("lzh"), "…so the diff finds nothing to re-derive"

      delta = Indexer.document_delta(@catalog, @src.id, ["urn:s"])
      assert_equal [@song.id, @prose.id].sort, delta.upserted_ids.to_a.sort
      refresh!(delta: delta)

      assert_equal [@song.id], under("oko")
      assert_empty under("lzh")
      assert_equal [@prose.id], lane_match('"六龍"')
    end

    def test_a_document_delta_removes_withdrawn_rows_and_refuses_strangers
      @catalog[:passages].where(id: @prose.id).update(withdrawn: true)
      delta = Indexer.document_delta(@catalog, @src.id, ["urn:s"])
      assert_equal [@song.id], delta.upserted_ids.to_a
      assert_equal [@prose.id], delta.removed_ids.to_a

      error = assert_raises(Nabu::Error) { Indexer.document_delta(@catalog, @src.id, ["urn:nope"]) }
      assert_includes error.message, "urn:nope"
      other = Nabu::Store::Source.create(slug: "o", name: "o", adapter_class: "TestAdapter", license_class: "open")
      error = assert_raises(Nabu::Error) { Indexer.document_delta(@catalog, other.id, ["urn:s"]) }
      assert_includes error.message, "not a document of this source"
    end

    def test_a_source_outside_the_built_scope_is_hands_off
      @fulltext[Indexer::CJK_SCOPE_TABLE].where(slug: "s").delete
      refresh!(delta: restage!(@song, "oko"), cjk_slugs: [])

      assert_equal [@song.id], under("lzh"), "not flagged and not in scope: the lane is the rebuild's"
    end
  end
end
