# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Nabu::Store::SourceWords (migration 083): each source's running words
  # per passage language, read off the full-text index's size record by
  # the tier runs' id ranges, and the copy runs the word commands leave
  # out — the work registry's other editions of a work and the
  # same-sentence copies that are not the counted ones.
  class SourceWordsTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    def setup
      @dir = Dir.mktmpdir("nabu-source-words")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @p = source("p")
      @q = source("q")
    end

    def teardown
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug.upcase, adapter_class: "T", license_class: "open")
    end

    def document(source, urn, texts, language: "grc")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                         content_sha256: urn, revision: 1, withdrawn: false)
      texts.each_with_index do |entry, i|
        text, lang = entry.is_a?(Array) ? entry : [entry, language]
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{urn}:#{i + 1}", sequence: i + 1, language: lang,
          text: text, text_normalized: Nabu::Normalize.search_form(text.to_s, language: lang || "und"),
          content_sha_raw: "#{urn}#{i}", revision: 1, withdrawn: false
        )
      end
      doc
    end

    def work(key, holdings)
      id = @catalog[:works].insert(key: key, title: key, language: "grc", identifiers: "[]", names: "[]",
                                   documents: holdings.size)
      holdings.each do |doc, role|
        @catalog[:work_documents].insert(work_id: id, document_id: doc.id, role: role, basis: "test")
      end
    end

    def index!(catalog = @catalog)
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::SourceStats.derive!(catalog, note: "test")
      counts = catalog[:sources].select_map(:id).to_h do |id|
        docs = catalog[:documents].where(source_id: id)
        [id, [docs.count, catalog[:passages].where(document_id: docs.select(:id)).count]]
      end
      Nabu::Store::SourceAggregates.set_counts!(catalog, counts)
      Nabu::Store::SourceAggregates.index_rebuilt!(catalog)
      Nabu::Store::TierRuns.rebuild!(catalog: catalog)
    end

    def build!(catalog = @catalog)
      Nabu::Store::SourceWords.rebuild!(catalog: catalog, fulltext_path: @fulltext_path, precedence: [])
    end

    def sizes = @catalog[:source_words].select_map(%i[source_id language passages words]).sort

    def test_counts_each_sources_words_per_passage_language
      document(@p, "urn:p:a", ["μῆνιν ἄειδε θεὰ", "Πηληϊάδεω Ἀχιλῆος", ["arma uirumque", "lat"]])
      document(@p, "urn:p:b", ["οὐλομένην", ["ζ", nil]])
      document(@q, "urn:q:a", ["arma uirumque cano", "Troiae qui primus"], language: "lat")
      index!
      summary = build!
      assert_nil summary.problem
      assert_equal [[@p.id, "", 1, 1], [@p.id, "grc", 3, 6], [@p.id, "lat", 1, 2], [@q.id, "lat", 2, 6]], sizes
      assert_equal 15, summary.words
      assert_equal [@p.id, @q.id].to_set, Nabu::Store::SourceWords.current_source_ids(@catalog)
    end

    # Passages filed after the tier runs were built are read row by row.
    def test_passages_past_the_tier_runs_mark_are_counted
      document(@p, "urn:p:a", ["α β γ"])
      index!
      document(@q, "urn:q:late", ["δ ε"])
      index_only!
      build!
      assert_equal [[@p.id, "grc", 1, 3], [@q.id, "grc", 1, 2]], sizes
    end

    # The fullest edition of a work is the text; the other editions, and
    # an excerpt held by another source, are copies; a witness, a
    # translation and an excerpt of a work no edition holds are not.
    def test_the_work_registrys_other_editions_are_copy_runs
      full = document(@p, "urn:p:il", ["μῆνιν ἄειδε", "θεὰ Πηληϊάδεω", "Ἀχιλῆος"])
      second = document(@q, "urn:q:il", ["μῆνιν ἄειδε θεὰ"])
      excerpt = document(@q, "urn:q:il-1", ["Ἀχιλῆος οὐλομένην"])
      witness = document(@q, "urn:q:pap", ["μῆνιν"])
      english = document(@q, "urn:q:en", ["sing goddess"], language: "eng")
      work("iliad", [[full, "edition"], [second, "edition"], [excerpt, "excerpt"], [witness, "witness"],
                     [english, "translation"]])
      part_a = document(@q, "urn:q:hymn1", ["ܫܘܒܚܐ"], language: "syc")
      part_b = document(@q, "urn:q:hymn2", ["ܠܐܠܗܐ"], language: "syc")
      work("hymns", [[part_a, "excerpt"], [part_b, "excerpt"]])
      index!
      summary = build!
      runs = @catalog[:word_copy_runs].order(:lo).select_map(%i[source_id primary_source_id language passages words])
      assert_equal [[@q.id, @p.id, "grc", 2, 5]], runs
      assert_equal 2, summary.copy_passages
    end

    # The fullest edition is the one with the most words, whatever grain
    # its passages are cut at: a treebank's three short sentences copy the
    # edition's one long section, not the other way round.
    def test_the_fullest_edition_is_read_in_words_not_passages
      section = document(@p, "urn:p:hdt", ["Ἡροδότου Ἁλικαρνησσέος ἱστορίης ἀπόδεξις ἥδε ὡς μήτε"])
      sentences = document(@q, "urn:q:hdt", %w[Ἡροδότου Ἁλικαρνησσέος ἱστορίης])
      work("hdt", [[section, "edition"], [sentences, "edition"]])
      index!
      build!
      assert_equal [[@q.id, @p.id, 3]],
                   @catalog[:word_copy_runs].select_map(%i[source_id primary_source_id passages])
    end

    # A linked same-sentence copy that is not the counted one is a copy of
    # the counted copy's source.
    def test_same_sentence_copies_that_are_not_counted_are_copy_runs
      kept = document(@p, "urn:p:t", ["ἐν ἀρχῇ ἦν ὁ λόγος"])
      copy = document(@q, "urn:q:t", ["ἐν ἀρχῇ ἦν ὁ λόγος", "ἄλλο τι"])
      ids = [kept, copy].map { |doc| @catalog[:passages].where(document_id: doc.id).order(:id).get(:id) }
      [[ids[0], @p.id, true], [ids[1], @q.id, false]].each do |id, source_id, counted|
        @catalog[:same_sentence_links].insert(passage_id: id, source_id: source_id, language: "grc", group_key: "k",
                                              words: 5, gold_lemmas: 5, linked: true, counted: counted)
      end
      index!
      build!
      assert_equal [[ids[1], ids[1], @q.id, @p.id, 1, 5]],
                   @catalog[:word_copy_runs].select_map(%i[lo hi source_id primary_source_id passages words])
    end

    # The stamps read the same under any time zone of the reading
    # process; an offset-carrying stamp of the earlier code reads stale.
    def test_the_stamps_read_current_under_any_time_zone
      document(@p, "urn:p:a", ["α"])
      current = -> { Nabu::Store::SourceWords.current_source_ids(@catalog).include?(@p.id) }
      with_zone("UTC") do
        index!
        build!
        assert current.call, "built and read under UTC"
      end
      with_zone("Europe/Paris") do
        assert current.call, "built under UTC, read in Paris"
        build!
        assert current.call, "built and read in Paris"
      end
      with_zone("UTC") { assert current.call, "built in Paris, read under UTC" }
    end

    # A stamp of the earlier code (Time#to_s, with the writer's offset)
    # reads current under the zone that wrote it, stale under another.
    def test_an_earlier_stamp_reads_as_it_did_until_rebuilt
      document(@p, "urn:p:a", ["α"])
      with_zone("Europe/Paris") do
        index!
        build!
        at = @catalog[:source_aggregates].where(source_id: @p.id).get(:last_index_refresh_at)
        @catalog[Nabu::Store::SourceWords::STAMPS_TABLE].where(source_id: @p.id).update(refreshed_at: at.to_s)
        assert_includes Nabu::Store::SourceWords.current_source_ids(@catalog), @p.id
      end
      with_zone("UTC") { refute_includes Nabu::Store::SourceWords.current_source_ids(@catalog), @p.id }
    end

    def with_zone(zone)
      original = ENV.fetch("TZ", nil)
      ENV["TZ"] = zone
      yield
    ensure
      ENV["TZ"] = original
    end

    # A source whose index moved since the build is no longer current.
    def test_a_moved_source_is_no_longer_current
      document(@p, "urn:p:a", ["α"])
      document(@q, "urn:q:a", ["β"])
      index!
      build!
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @q.id)
      assert_equal [@p.id].to_set, Nabu::Store::SourceWords.current_source_ids(@catalog)
    end

    def test_a_catalogue_without_the_tier_runs_builds_nothing_and_says_why
      document(@p, "urn:p:a", ["α"])
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      summary = build!
      assert_match(/tier runs/, summary.problem)
      assert_match(/NOT BUILT/, Nabu::Store::SourceWords.report_line(summary))
      refute Nabu::Store::SourceWords.built?(@catalog)
    end

    private

    def index_only!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
    end

    def builder_law_catalog
      document(@p, "urn:p:law", ["α β"])
      index!
      @catalog
    end

    def builder_law_build!(db) = build!(db)

    def builder_law_starve!(db)
      FileUtils.rm_f(@fulltext_path)
      db
    end

    def builder_law_rows(db) = db[:source_words]
  end
end
