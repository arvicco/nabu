# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"

module Store
  # Between the code that knows lemma layers and the full rebuild that
  # builds the layered lemma table, the live fulltext file keeps the OLD
  # shape (OldLemmaShape: no layer_source_id, the four-column postings
  # index, no passage_lemma_layers). Every reader must answer exactly as
  # on the new shape with no layer rows, and a slice refresh must write
  # old-shape rows — never alter the table, never fall back to the whole
  # index.
  class LemmaOldShapeTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-old-shape")
      @path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext(@path)
      @open = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                         license_class: "open")
      @nc = Nabu::Store::Source.create(slug: "nc", name: "NC", adapter_class: "TestAdapter", license_class: "nc")
      seed
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
      FileUtils.rm_rf(@dir)
    end

    def passage(doc, urn, sequence, text, lemmas)
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: urn, sequence: sequence, language: "grc", text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
        annotations_json: JSON.generate({ "tokens" => lemmas.map { |l, f| { "lemma" => l, "form" => f } } }),
        content_sha_raw: "x", revision: 1
      )
    end

    # Real UD grc PROIEL attestations (the lemma-search fixture pairs), in
    # an open and an nc document, plus a parallels echo pair.
    def seed
      open_doc = Nabu::Store::Document.create(source_id: @open.id, urn: "urn:d:open", title: "Open", language: "grc",
                                              content_sha256: "x", revision: 1)
      nc_doc = Nabu::Store::Document.create(source_id: @nc.id, urn: "urn:d:nc", title: "NC", language: "grc",
                                            content_sha256: "x", revision: 1)
      passage(open_doc, "urn:d:open:1", 0, "σὺ δὲ εἶπας ἄρτος στόμα",
              [%w[λέγω εἶπας], %w[ἄρτος ἄρτος], %w[στόμα στόμα]])
      passage(open_doc, "urn:d:open:2", 1, "λέγειν ἢ εἰπεῖν", [%w[λέγω λέγειν], %w[λέγω εἰπεῖν]])
      passage(nc_doc, "urn:d:nc:1", 0, "λέγει ἄρτον στόματι", [%w[λέγω λέγει], %w[ἄρτος ἄρτον], %w[στόμα στόματι]])
    end

    # Every reader's answer, as plain data.
    def answers
      search = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      concord = Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext)
      mcp = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
      parallels = Nabu::Query::Parallels.new(catalog: @catalog, fulltext: @fulltext)
      {
        run: search.run("λέγω").map(&:to_h),
        run_open: search.run("λέγω", license: "open").map(&:to_h),
        run_gold: search.run("λέγω", gold_only: true, license: "nc").map(&:to_h),
        count: [search.count("λέγω"), search.count("λέγω", license: "open"),
                search.bounded_count("λέγω", ceiling: 100, license: "nc")],
        concord: concord.run(lemma: "λέγω").map(&:to_h),
        concord_open: concord.run(lemma: "λέγω", license: "open").map(&:to_h),
        mcp: JSON.parse(mcp.call("nabu_search", { "lemma" => "λέγω" })[:content].first[:text]).fetch("matches"),
        echoes: parallels.run("urn:d:open:1").lemma_echoes.map(&:to_h),
        echoes_open: parallels.run("urn:d:open:1", license: "open").lemma_echoes.map(&:to_h)
      }
    end

    def rollup_rows
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @path)
      @catalog[:lemma_rollup].order(:lemma, :source_id).all.map { |row| row.except(:id) }
    end

    def test_every_reader_answers_the_old_shape_as_the_new
      @fulltext.disconnect
      @fulltext = Nabu::Store.connect_fulltext(@path)
      new_shape = answers
      new_rollup = rollup_rows
      OldLemmaShape.downgrade!(@fulltext)
      refute_includes @fulltext[:passage_lemmas].columns, :layer_source_id
      old_shape = answers
      assert_equal new_shape, old_shape
      refute_empty old_shape[:run]
      refute_empty old_shape[:echoes]
      assert_equal new_rollup, rollup_rows, "the rollup reads NULL layers off an old-shape file"
      assert(rollup_rows.all? { |row| row[:layer_source_id].nil? })
      profile = Nabu::Query::LemmaProfile.new(catalog: @catalog).run("λέγω", language: "grc")
      assert_equal(%w[nc open], profile.sources.map(&:slug).sort)
      collected = []
      Nabu::Export::Lemmas.new(catalog: @catalog).each_row { |row| collected << row }
      assert_equal([[%w[open open]], [%w[nc nc]]].sort, collected.map(&:draws).uniq.sort)
    end

    # A sync's slice refresh on an old-shape file: old-shape rows, no
    # ALTER, no whole-index fallback, and a registered layer lays nothing
    # (its rows wait for the rebuild).
    def test_a_slice_refresh_on_the_old_shape_writes_old_shape_rows_and_never_rebuilds
      OldLemmaShape.downgrade!(@fulltext)
      before = @fulltext[:passage_lemmas].order(:passage_id, :lemma_folded).all
      Nabu::Store::Passage.first(urn: "urn:d:open:2").update(
        annotations_json: JSON.generate({ "tokens" => [{ "lemma" => "λέγω", "form" => "λέγειν" }] }),
        content_sha_raw: "y", revision: 2
      )
      layer = Nabu::Store::LemmaLayers::Layer.new(slug: "nc", target: "open", language: "grc", dir: @dir)
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "open",
                                           lemma_layers: [layer])
      # A whole-index fallback (Indexer.rebuild!) would recreate the table
      # in the new shape — the column check below catches it too.
      assert_equal %i[lemma_folded lemma_raw passage_id language surface_forms tier tokens],
                   @fulltext[:passage_lemmas].columns, "the table is never altered nor rebuilt"
      refute @fulltext.table_exists?(Nabu::Store::LemmaLayers::LAYERS_TABLE)
      assert_equal before.size, @fulltext[:passage_lemmas].count
      postings = @fulltext.indexes(:passage_lemmas).fetch(Nabu::Store::Indexer::LEMMA_POSTINGS_INDEX)
      assert_equal %i[lemma_folded tier passage_id language], postings[:columns]
      # The bulk-apply index cycle (lemma-enrich --index) rebuilds the
      # postings index in the table's own shape.
      Nabu::Store::Indexer.cycle_lemma_indexes(@fulltext) { nil }
      postings = @fulltext.indexes(:passage_lemmas).fetch(Nabu::Store::Indexer::LEMMA_POSTINGS_INDEX)
      assert_equal %i[lemma_folded tier passage_id language], postings[:columns]
    end
  end
end
