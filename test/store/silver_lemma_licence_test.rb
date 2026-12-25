# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"

module Store
  # The Classical Syriac silver lane (Store::SilverLemmaIndexer) matches
  # forms against SEDRA, CC BY-NC 4.0, and stamps its shelf records
  # license_class "nc". Projected onto an OPEN passage, those rows must read
  # as nc on every reader that filters or publishes by licence — the open
  # views never show them, the full views do, labelled nc and credited to
  # SEDRA. One rig, every surface, rows written by the real projection.
  class SilverLemmaLicenceTest < Minitest::Test
    include StoreTestDB

    LEMMA = "ܡܠܟܐ"

    def setup
      @dir = Dir.mktmpdir("nabu-silver-licence")
      @path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext(@path)
      @open = Nabu::Store::Source.create(slug: "peshitta", name: "Peshitta", adapter_class: "TestAdapter",
                                         license_class: "open", enabled: true)
      @sedra = Nabu::Store::Source.create(slug: "sedra", name: "SEDRA", adapter_class: "TestAdapter",
                                          license_class: "nc")
      seed
    end

    def teardown
      @fulltext.disconnect
      FileUtils.rm_rf(@dir)
    end

    # Two open passages: the first lemmatized only by the SEDRA lane (an nc
    # shelf record), the second by its own open annotation.
    def seed
      doc = Nabu::Store::Document.create(source_id: @open.id, urn: "urn:d:pesh", title: "Kings", language: "syc",
                                         content_sha256: "x", revision: 1)
      passage(doc, "urn:d:pesh:1", 0, "ܘܡܠܟܐ ܕܘܝܕ", [])
      passage(doc, "urn:d:pesh:2", 1, "ܡܠܟܐ", [[LEMMA, "ܡܠܟܐ"]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      shelf = Nabu::LemmaShelf.new(dir: File.join(@dir, "local-lemmas"))
      shelf.append_batch!(language: "syc", records: [
                            Nabu::LemmaShelf::Record.new(
                              urn: "urn:d:pesh:1", language: "syc", source: "peshitta", model: "sedra",
                              model_version: "5.0", package: "syc:consonantal-exact-all",
                              tokens: [["ܘܡܠܟܐ", LEMMA, "X"], %w[ܕܘܝܕ ܕܘܝܕ X]],
                              generated_at: "2026-12-24T00:00:00Z", license_class: "nc"
                            )
                          ])
      result = Nabu::Store::SilverLemmaIndexer.apply!(catalog: @catalog, fulltext: @fulltext, shelf: shelf,
                                                      update_frequencies: true)
      assert_equal 1, result.passages_indexed
    end

    def passage(doc, urn, sequence, text, lemmas)
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: urn, sequence: sequence, language: "syc", text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: "syc"),
        annotations_json: JSON.generate({ "tokens" => lemmas.map { |l, f| { "lemma" => l, "form" => f } } }),
        content_sha_raw: "x", revision: 1
      )
    end

    def search = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)

    def pairs(hits) = hits.map { |hit| [hit.urn, hit.license_class] }.sort

    def test_search_lemma_open_view_never_shows_the_nc_row_the_full_view_labels_it
      assert_equal [%w[urn:d:pesh:1 nc], %w[urn:d:pesh:2 open]], pairs(search.run(LEMMA))
      assert_equal [%w[urn:d:pesh:2 open]], pairs(search.run(LEMMA, license: "open"))
      assert_equal [%w[urn:d:pesh:1 nc]], pairs(search.run(LEMMA, license: "nc"))
      assert_equal 1, search.count(LEMMA, license: "open")
      assert_equal 2, search.count(LEMMA)
    end

    def test_the_concordance_under_a_licence
      concord = Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal [%w[urn:d:pesh:1 nc], %w[urn:d:pesh:2 open]],
                   concord.run(lemma: LEMMA).map { |row| [row.urn, row.license_class] }.sort
      assert_equal %w[urn:d:pesh:2], concord.run(lemma: LEMMA, license: "open").map(&:urn)
      assert_equal %w[urn:d:pesh:2], concord.page(lemma: LEMMA, hold_out: ["nc"]).rows.map(&:urn)
    end

    def test_the_assistants_lemma_search
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, ledger: nil, links: nil, registry: nil,
                                   enabled_slugs: nil, pleiades: nil, sign_list: nil, tibetan_words: nil,
                                   lects: nil, readings: nil, hieroglyphs: nil, lect_rules: nil,
                                   lect_override_tiers: nil, vectors: nil, jsesh_signs: nil)
      read = ->(args) { JSON.parse(tools.call("nabu_search", args)[:content].fetch(0).fetch(:text)) }
      full = read.call({ "lemma" => LEMMA }).fetch("matches")
      assert_equal [%w[urn:d:pesh:1 nc], %w[urn:d:pesh:2 open]],
                   full.map { |hit| hit.values_at("urn", "license_class") }.sort
      open_only = read.call({ "lemma" => LEMMA, "license" => "open" }).fetch("matches")
      assert_equal([%w[urn:d:pesh:2 open]], open_only.map { |hit| hit.values_at("urn", "license_class") })
    end

    # The rollup keys the nc rows by SEDRA, so the lemma desk credits SEDRA
    # and `export lemmas` carries the cell as nc, drawing on SEDRA — an
    # open-only export (the frame re-checks every draw) never carries it.
    def test_the_rollup_the_lemma_card_and_export_lemmas
      @fulltext.disconnect
      Nabu::Store::LemmaRollup.rebuild!(catalog: @catalog, fulltext_path: @path)
      @fulltext = Nabu::Store.connect_fulltext(@path)
      folded = Nabu::Normalize.search_form(LEMMA, language: "syc")
      cells = @catalog[:lemma_rollup].where(lemma: folded).order(:grade)
                                     .select_map(%i[grade source_id layer_source_id])
      assert_equal [["gold", @open.id, nil], ["silver", @open.id, @sedra.id]], cells

      shares = Nabu::Query::LemmaProfile.new(catalog: @catalog).run(LEMMA, language: "syc").sources
      assert_equal({ "peshitta" => [1, 0], "sedra" => [0, 1] },
                   shares.to_h { |share| [share.slug, [share.gold, share.silver]] })

      rows = []
      Nabu::Export::Lemmas.new(catalog: @catalog, langs: ["syc"]).each_row { |row| rows << row }
      silver = rows.find { |row| row.values[5] == "silver" && row.values.first == folded }
      assert_equal %w[sedra nc], silver.values.values_at(6, 12)
      assert_equal [%w[peshitta open], %w[sedra nc]], silver.draws
    end
  end
end
