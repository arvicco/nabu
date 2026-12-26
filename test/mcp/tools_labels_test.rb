# frozen_string_literal: true

require "test_helper"

module MCP
  # The label fields every text and entry record carries for the pages and
  # the assistants alike: a search hit gains its language and lect by name,
  # the family it descends from, its kind and its place beside the date;
  # the passage record, the document record, the translation view's sides,
  # the other holdings of a work and each dictionary entry and overview
  # row gain their names and family. Additive — existing keys unchanged —
  # and absent facts are absent keys.
  class ToolsLabelsTest < Minitest::Test
    include StoreTestDB

    LETTER = "urn:nabu:oracc:letter"
    BARE = "urn:nabu:oracc:bare"
    AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"
    AENEID_ENG = "urn:cts:latinLit:phi0690.phi003.perseus-eng1"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      oracc = source("oracc", "open")
      perseus = source("perseus-latin", "attribution")
      letter = document(oracc, LETTER, "Letter", "akk", "ana belija qibima")
      document(oracc, BARE, "Fragment", "xyz", "qibima ana")
      @catalog[:document_facets].insert(document_id: letter.id, facet: "lect", value: "akk:ob",
                                        raw: "rule:akk-period")
      @catalog[:document_facets].insert(document_id: letter.id, facet: "kind", value: "letter")
      @catalog[:document_axes].insert(document_id: letter.id, not_before: -1800, not_after: -1750,
                                      date_class: "artifact", axis_source: "test", place_name: "Sippar")
      aeneid = document(perseus, AENEID, "Aeneid", "lat", "arma virumque cano")
      document(perseus, AENEID_ENG, "Aeneid", "eng", "Arms and the man I sing")
      @catalog[:document_axes].insert(document_id: aeneid.id, not_before: -29, not_after: -19,
                                      date_class: "composition", axis_source: "test")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      shelf(oracc, "sem-pro-lex", "sem-pro", "sem:pro", "*kalb-", "dog")
      shelf(oracc, "lat-lex", "lat", "lat", "arma", "arms")
    end

    def teardown
      @fulltext.disconnect
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class,
                                 enabled: true)
    end

    def document(source, urn, title, language, line)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                         content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1.1", sequence: 1, language: language,
                                  text: line, text_normalized: Nabu::Normalize.search_form(line, language: language),
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)
      doc
    end

    def shelf(source, slug, language, lect, headword, gloss)
      dictionary = Nabu::Store::Dictionary.create(source_id: source.id, slug: slug, title: slug, language: language)
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: dictionary.id, urn: "urn:nabu:dict:#{slug}:1", entry_id: "1", key_raw: headword,
        headword: headword, headword_folded: headword.delete("*"), gloss: gloss, body: "#{headword} #{gloss}",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      @catalog[:dictionary_stats].insert(dictionary_id: dictionary.id, slug: slug, source_id: source.id,
                                         language: language, lect: lect, entries: 1)
    end

    def call(tool, args, lects: LabelRegistry.lects)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: lects)
      JSON.parse(tools.call(tool, args)[:content][0][:text])
    end

    def hit(query)
      call("nabu_search", { "query" => query }).fetch("matches").first
    end

    def test_a_search_hit_carries_its_language_lect_family_kind_and_place
      letter = hit("belija")

      assert_equal "akk", letter.fetch("language"), "the code stays"
      assert_equal "Akkadian", letter.fetch("language_name")
      assert_equal "akk:ob", letter.fetch("lect")
      assert_equal "Old Babylonian Akkadian", letter.fetch("lect_name")
      assert_equal "afa", letter.fetch("family")
      assert_equal "letter", letter.fetch("kind")
      assert_equal "Sippar", letter.fetch("place")
      assert_equal "artifact", letter.dig("date", "basis"), "the date is unchanged beside them"
    end

    # The work a hit comes from: its document's title and author, each
    # present only when held (the page's search rows read them).
    def test_a_search_hit_names_its_work_title_and_author
      @catalog[:document_facets].insert(document_id: @catalog[:documents].where(urn: LETTER).get(:id),
                                        facet: "author", value: "Abi-ili")
      letter = hit("belija")
      assert_equal "Letter", letter.fetch("title")
      assert_equal "Abi-ili", letter.fetch("author")
      @catalog[:documents].where(urn: AENEID).update(title: nil)
      aeneid = hit("virumque")
      refute aeneid.key?("title"), "no title held, no title key"
      refute aeneid.key?("author"), "no author held, no author key"
      @catalog[:documents].where(urn: AENEID).update(title: AENEID)
      refute hit("virumque").key?("title"), "the document's own address is no title"
    end

    def test_a_hit_carries_the_tier_of_the_ruling_behind_its_lect_below_certain
      @catalog[:document_facets].where(facet: "lect").update(raw: "override:oracc")
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: LabelRegistry.lects,
                                   lect_override_tiers: { "oracc" => { "akk" => "approximation" } })
      letter = JSON.parse(tools.call("nabu_search", { "query" => "belija" })[:content][0][:text])["matches"].first

      assert_equal "probable", letter.dig("lect_certainty", "tier")
      refute hit("belija").key?("lect_certainty"), "an untiered basis adds no certainty key"
    end

    def test_a_hit_with_no_lect_kind_or_place_carries_none_of_those_keys
      aeneid = hit("virumque")

      assert_equal "Latin", aeneid.fetch("language_name")
      assert_equal "ine", aeneid.fetch("family")
      assert_equal "composition", aeneid.dig("date", "basis")
      %w[lect lect_name kind place].each { |key| refute aeneid.key?(key), "no #{key} held, no #{key} key" }
    end

    def test_a_language_nobody_names_has_no_name_key_never_an_unknown
      fragment = call("nabu_search", { "query" => "qibima", "lang" => "xyz" }).fetch("matches").first

      assert_equal "xyz", fragment.fetch("language")
      %w[language_name family lect_name].each { |key| refute fragment.key?(key) }
      refute_includes JSON.generate(fragment), "unknown"
    end

    def test_without_the_registry_the_hit_keeps_its_old_shape_plus_kind_and_place
      letter = call("nabu_search", { "query" => "belija" }, lects: nil).fetch("matches").first

      refute letter.key?("family")
      refute letter.key?("lect_name")
      assert_equal "letter", letter.fetch("kind")
    end

    def test_the_passage_record_carries_names_family_and_kind
      body = call("nabu_show", { "urn" => "#{LETTER}:1.1" })

      assert_equal "Akkadian", body.fetch("language_name")
      assert_equal "Old Babylonian Akkadian", body.fetch("lect_name")
      assert_equal "afa", body.fetch("family")
      assert_equal [{ "value" => "letter" }], body.fetch("kind")
      assert_equal "Sippar", body.dig("timeline", "place"), "the place stays where it was"
    end

    def test_the_document_record_and_its_lines_carry_names
      body = call("nabu_show", { "urn" => LETTER })

      assert_equal "Akkadian", body.fetch("language_name")
      assert_equal "akk:ob", body.fetch("lect")
      assert_equal "Old Babylonian Akkadian", body.fetch("lect_name")
      assert_equal "afa", body.fetch("family")
    end

    def test_both_sides_of_the_translation_view_carry_names
      body = call("nabu_show", { "urn" => "#{AENEID}:1.1", "parallel" => true })

      assert_equal "Latin", body.dig("left", "language_name")
      assert_equal "ine", body.dig("left", "family")
      refute body.fetch("right").key?("family"), "English is not in this small registry"
    end

    def test_a_dictionary_entry_takes_the_shelfs_own_lect
      body = call("nabu_define", { "lemma" => "kalb-" })
      entry = body.fetch("entries").first

      assert_equal "sem-pro", entry.fetch("language")
      assert_equal "sem:pro", entry.fetch("lect")
      assert_equal "Proto-Semitic", entry.fetch("lect_name")
      assert_equal "afa", entry.fetch("family")
      row = body.fetch("overview").first
      assert_equal "Proto-Semitic", row.fetch("lect_name")
      assert_equal "afa", row.fetch("family")
    end

    def test_an_entry_on_a_shelf_without_its_own_lect_takes_the_entrys_language
      entry = call("nabu_define", { "lemma" => "arma" }).fetch("entries").first

      assert_equal "Latin", entry.fetch("language_name")
      assert_equal "ine", entry.fetch("family")
      refute entry.key?("lect"), "a shelf whose lect is its own code claims nothing more"
    end

    def test_an_entry_opened_by_its_address_carries_the_same_labels
      body = call("nabu_show", { "urn" => "urn:nabu:dict:sem-pro-lex:1" })

      assert_equal "Proto-Semitic", body.fetch("lect_name")
      assert_equal "afa", body.fetch("family")
    end
  end
end
