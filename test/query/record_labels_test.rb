# frozen_string_literal: true

require "test_helper"

module Query
  # Query::RecordLabels — the label facts of a text or an entry, read once
  # for a page: names from the lect registry (else the library's own
  # language names), the family as the top anchor of the line of descent,
  # and the document's date, lect, kind and place. Absent facts are absent.
  class RecordLabelsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "oracc", name: "Oracc", adapter_class: "TestAdapter",
                                          license_class: "open", enabled: true)
      @letter = document(source, "urn:nabu:oracc:letter", "akk")
      @bare = document(source, "urn:nabu:oracc:bare", "xyz")
      @catalog[:document_facets].insert(document_id: @letter.id, facet: "lect", value: "akk:ob", raw: "rule:akk-period")
      @catalog[:document_facets].insert(document_id: @letter.id, facet: "kind", value: "letter")
      @catalog[:document_axes].insert(document_id: @letter.id, not_before: -1800, not_after: -1750,
                                      date_class: "artifact", axis_source: "test", place_name: "Sippar")
      @labels = Nabu::Query::RecordLabels.new(catalog: @catalog, lects: LabelRegistry.lects)
    end

    def document(source, urn, language)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                         content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1", sequence: 1, language: language,
                                  text: "a", text_normalized: "a", annotations_json: "{}",
                                  content_sha_raw: "x", revision: 1)
      doc
    end

    def test_names_come_from_the_registry_with_the_family_at_the_root_of_descent
      assert_equal({ language_name: "Latin", family: "ine" }, @labels.names("lat"))
      assert_equal({ language_name: "Akkadian", lect_name: "Old Babylonian Akkadian", family: "afa" },
                   @labels.names("akk", lect: "akk:ob"))
      assert_equal({ language_name: "Sumerian", family: "sux" }, @labels.names("sux"), "an isolate is its own root")
    end

    def test_a_large_family_gives_the_first_level_branch_below_its_root
      labels = Nabu::Query::RecordLabels.new(catalog: @catalog, lects: LabelRegistry.lects, branching_family_size: 4)

      assert_equal "itc", labels.names("lat").fetch(:branch), "Latin descends through Proto-Italic to Italic"
      assert_equal "grk", labels.names("grc", lect: "grc:koi").fetch(:branch)
      assert_equal "sem", labels.names("akk", lect: "akk:ob").fetch(:branch)
      assert_equal "egy", labels.names("egy").fetch(:branch), "a language straight under the root is its own branch"
      refute labels.names("ine", lect: "ine:pro").key?(:branch), "the root itself has no branch"
      refute labels.names("sux").key?(:branch), "an isolate has none"
      refute @labels.names("lat").key?(:branch), "a family below the size threshold keeps one colour"
    end

    # The stage names are the real registry's (test/support/label_registry.rb).
    def test_a_stage_named_by_period_and_dialect_alone_takes_its_languages_name
      {
        "akk:ob" => "Old Babylonian Akkadian", "akk:na" => "Neo-Assyrian Akkadian",
        "egy:mid" => "Middle Egyptian", "egy:dem" => "Demotic", "grc:koi" => "Koine Greek",
        "grc:hom" => "Epic (Homeric) Greek", "nb:riks" => "Riksmål", "sem:pro" => "Proto-Semitic",
        "lat:cla" => "Classical Latin"
      }.each do |lect, name|
        assert_equal name, @labels.names(lect.split(":").first, lect: lect).fetch(:lect_name), lect
      end
    end

    def test_a_codemap_spelling_takes_its_anchors_name_and_family
      assert_equal({ language_name: "Latin", family: "ine" }, @labels.names("la"))
      assert_equal "Proto-Semitic", @labels.names("sem-pro", lect: "sem:pro").fetch(:lect_name)
    end

    def test_a_code_nobody_names_carries_no_label_keys
      assert_equal({}, @labels.names("xyz"))
      assert_equal({}, Nabu::Query::RecordLabels.new(catalog: @catalog).names("lat"), "no registry, no census")
    end

    def test_the_librarys_own_language_name_stands_in_where_the_registry_has_none
      @catalog[:language_records].insert(lang_code: "xyz", kind: "name", body: "Xyzian", source: "dossier")
      assert_equal({ language_name: "Xyzian" }, @labels.names("xyz"))
    end

    def test_a_passage_carries_its_documents_date_lect_kind_and_place
      facts = @labels.passages(["urn:nabu:oracc:letter:1", "urn:nabu:oracc:bare:1"])

      letter = facts.fetch("urn:nabu:oracc:letter:1")
      assert_equal "akk:ob", letter.fetch(:lect)
      assert_equal "rule:akk-period", letter.fetch(:lect_basis)
      assert_equal "letter", letter.fetch(:kind)
      assert_equal "Sippar", letter.fetch(:place)
      assert_equal "artifact", letter.dig(:date, :basis)
      refute_nil letter.dig(:date, :span)
      assert_equal({}, facts.fetch("urn:nabu:oracc:bare:1"), "an undated, unplaced, unclassed document: nothing")
    end

    def test_the_hit_line_prints_the_parts_held_in_order
      facts = @labels.passages(["urn:nabu:oracc:letter:1"]).fetch("urn:nabu:oracc:letter:1")
      line = Nabu::Query::RecordLabels.line(names: @labels.names("akk", lect: facts[:lect]),
                                            facts: facts, license_class: "open")
      assert_match(/\AOld Babylonian Akkadian · .+ \(artifact\) · letter · Sippar · open\z/, line)
      assert_equal "open", Nabu::Query::RecordLabels.line(names: {}, facts: {}, license_class: "open"),
                   "a language nobody names adds no part; the line prints its code already"
    end

    def test_a_shelf_lect_is_its_census_lect_when_it_says_more_than_the_code
      source = Nabu::Store::Source.create(slug: "lexica", name: "Lexica", adapter_class: "TestAdapter",
                                          license_class: "open", enabled: true)
      %w[sem-pro-lex grc-lex].zip(%w[sem-pro grc], %w[sem:pro grc]).each do |slug, language, lect|
        shelf = Nabu::Store::Dictionary.create(source_id: source.id, slug: slug, title: slug, language: language)
        @catalog[:dictionary_stats].insert(dictionary_id: shelf.id, slug: slug, source_id: source.id,
                                           language: language, lect: lect, entries: 1)
      end
      assert_equal({ "sem-pro-lex" => "sem:pro" }, @labels.shelf_lects(%w[sem-pro-lex grc-lex]))
    end
  end
end
