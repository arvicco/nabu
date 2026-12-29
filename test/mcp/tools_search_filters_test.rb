# frozen_string_literal: true

require "test_helper"

module MCP
  # The command line's search filters an assistant asks as arguments:
  # exact (the stored glyphs, no fold), word (whole words only), gold_only
  # (a lemma's hand-verified rows), loans (a loan-origin code) and within
  # (a geo radius over the find-locations sources assert) — each a plain
  # pass-through of the option Query::Search / Query::LemmaSearch already
  # take, refused where the command line refuses its flag, and written in
  # the equivalent command. nabu_concord takes loans too.
  class ToolsSearchFiltersTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(slug: "texts", name: "Texts", adapter_class: "T", license_class: "open")
      lunyu = document("urn:d:kr", "lzh")
      passage(lunyu, "urn:d:kr:1", "不亦說乎，不亦樂乎", "lzh")
      iliad = document("urn:d:grc", "grc")
      passage(iliad, "urn:d:grc:whole", "ἦ μὲν οὖν", "grc")
      passage(iliad, "urn:d:grc:frag", "ἦμαρ ἤ", "grc")
      coptic = document("urn:d:cop", "cop")
      passage(coptic, "urn:d:cop:1", "ⲡⲛⲟⲩⲧⲉ ⲡⲛⲉⲩⲙⲁ", "cop", annotations: { "loans" => { "grc" => ["ⲡⲛⲉⲩⲙⲁ"] } })
      passage(coptic, "urn:d:cop:2", "ⲡⲛⲟⲩⲧⲉ ⲡⲉ", "cop")
      sigtuna = document("urn:d:sigtuna", "grc", place: [59.62, 17.72])
      passage(sigtuna, "urn:d:sigtuna:1", "στρατηγος", "grc")
      oslo = document("urn:d:oslo", "grc", place: [59.91, 10.75])
      passage(oslo, "urn:d:oslo:1", "στρατηγος", "grc")
      bellum = document("urn:d:lat", "lat")
      passage(bellum, "urn:d:lat:1", "hostis", "lat", annotations: lemmas("hostis"))
      passage(bellum, "urn:d:lat:2", "hostis", "lat", annotations: lemmas("hostis").merge("lemma_tier" => "silver"))
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def document(urn, language, place: nil)
      doc = Nabu::Store::Document.create(source_id: @open.id, urn: urn, title: urn, language: language,
                                         content_sha256: "x", revision: 1, withdrawn: false)
      if place
        @catalog[:document_axes].insert(document_id: doc.id, place_lat: place[0], place_lon: place[1],
                                        axis_source: "rundata")
      end
      doc
    end

    def lemmas(*names) = { "tokens" => names.map { |name| { "lemma" => name, "form" => name } } }

    def passage(document, urn, text, language, annotations: nil)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: (@sequence = @sequence.to_i + 1), language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: annotations && JSON.generate(annotations), content_sha_raw: "x", revision: 1,
        withdrawn: false
      )
    end

    def call(tool, args)
      result = @tools.call(tool, args)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def urns(args, tool: "nabu_search")
      rows = call(tool, args)
      (rows["matches"] || rows["rows"]).map { |row| row["urn"] }.sort
    end

    def test_exact_keeps_the_stored_glyphs
      assert_equal ["urn:d:kr:1"], urns({ "query" => "不亦説乎" })
      assert_empty urns({ "query" => "不亦説乎", "exact" => true })
      assert_equal ["urn:d:kr:1"], urns({ "query" => "不亦說乎", "exact" => true })
    end

    def test_word_keeps_whole_words
      assert_equal %w[urn:d:grc:frag urn:d:grc:whole], urns({ "query" => "ἦ", "exact" => true })
      page = call("nabu_search", { "query" => "ἦ", "exact" => true, "word" => true })

      assert_equal(["urn:d:grc:whole"], page["matches"].map { |hit| hit["urn"] })
      assert_equal "nabu search ἦ --exact --word --limit 10", page["command"]
    end

    def test_gold_only_keeps_the_gold_rows_of_a_lemma
      assert_equal %w[urn:d:lat:1 urn:d:lat:2], urns({ "lemma" => "hostis" })
      assert_equal ["urn:d:lat:1"], urns({ "lemma" => "hostis", "gold_only" => true })
    end

    def test_loans_keeps_the_passages_borrowing_from_the_code
      assert_equal ["urn:d:cop:1"], urns({ "query" => "ⲡⲛⲟⲩⲧⲉ", "loans" => "grc" })
      assert_equal ["urn:d:cop:1"], urns({ "query" => "ⲡⲛⲟⲩⲧⲉ", "loans" => "grc" }, tool: "nabu_concord")
    end

    def test_within_keeps_the_documents_found_inside_the_radius
      page = call("nabu_search", { "query" => "στρατηγος", "within" => "59.86,17.64,50" })

      assert_equal(["urn:d:sigtuna:1"], page["matches"].map { |hit| hit["urn"] })
      assert_includes page["command"], "--within 59.86,17.64,50"
      assert_equal %w[urn:d:oslo:1 urn:d:sigtuna:1], urns({ "query" => "στρατηγος", "within" => "59.86,17.64,400" })
    end

    def test_each_filter_is_refused_where_the_command_refuses_it
      [{ "lemma" => "hostis", "exact" => true },
       { "query" => "ἦ", "word" => true, "count" => true },
       { "query" => "hostis", "gold_only" => true },
       { "query" => "στρατηγος", "within" => "91,0,10" },
       { "query" => "στρατηγος", "within" => "uppsala" },
       { "query" => "ἦ", "fuzzy" => true, "exact" => true }].each do |args|
        assert_raises(Nabu::MCP::Tools::InvalidArguments, args.inspect) { @tools.call("nabu_search", args) }
      end
    end
  end
end
