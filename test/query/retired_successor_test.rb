# frozen_string_literal: true

require "test_helper"

module Query
  # A retired edition (upstream renamed or merged it; the attic keeps it)
  # whose successor holds the same citation leaves search at that citation
  # and stays readable by its address (CatalogJoin#visible_passages). The
  # urns are the live library's own shapes: Cicero's speeches (lat1 retired
  # beside lat2) and Livy (the per-book work phi00131 merged into phi001).
  class RetiredSuccessorTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @latin = Nabu::Store::Source.create(slug: "perseus-latin", name: "Perseus Latin",
                                          adapter_class: "Nabu::Adapters::PerseusLatin",
                                          license_class: "attribution")
    end

    def teardown
      @fulltext.disconnect
    end

    def document(urn, language: "lat", retired: false, withdrawn: false, source: @latin, metadata: {})
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "t", language: language,
                                   content_sha256: "x", revision: 1, retired_upstream: retired,
                                   withdrawn: withdrawn, metadata_json: JSON.generate(metadata))
    end

    def passage(doc, citation, text, sequence: 0)
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{doc.urn}:#{citation}", sequence: sequence, language: doc.language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: doc.language),
        content_sha_raw: "x", revision: 1
      )
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def search_urns(query, **)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).run(query, **).map(&:urn).sort
    end

    CICERO = "urn:cts:latinLit:phi0474.phi036"
    LIVY = "urn:cts:latinLit:phi0914"
    ILIAD = "urn:cts:greekLit:tlg0012.tlg001"

    def greek_source
      Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus Greek",
                                 adapter_class: "Nabu::Adapters::Perseus", license_class: "attribution")
    end

    def test_a_retired_edition_answers_only_through_its_successor
      passage(document("#{CICERO}.perseus-lat1", retired: true), "1.1", "quo usque tandem abutere")
      passage(document("#{CICERO}.perseus-lat2"), "1.1", "quo usque tandem abutere")
      rebuild!

      assert_equal ["#{CICERO}.perseus-lat2:1.1"], search_urns("abutere")
      assert_equal ["#{CICERO}.perseus-lat2:1.1"], search_urns("abutere", lang: "lat"),
                   "a catalog-side filter takes the same rule"
    end

    def test_a_retired_per_book_work_answers_through_the_merged_work
      passage(document("#{LIVY}.phi00131.perseus-lat1", retired: true), "31.1.1", "me quoque iuvat")
      passage(document("#{LIVY}.phi001.perseus-lat5"), "31.1.1", "me quoque iuvat")
      rebuild!

      assert_equal ["#{LIVY}.phi001.perseus-lat5:31.1.1"], search_urns("iuvat")
    end

    def test_a_retired_passage_the_successor_lacks_stays_in_search
      old = document("#{CICERO}.perseus-lat1", retired: true)
      passage(old, "1.1", "quo usque tandem abutere")
      passage(old, "9.9", "abutere periocha sola", sequence: 1)
      passage(document("#{CICERO}.perseus-lat2"), "1.1", "quo usque tandem abutere")
      rebuild!

      assert_equal ["#{CICERO}.perseus-lat1:9.9", "#{CICERO}.perseus-lat2:1.1"], search_urns("abutere")
    end

    def test_a_retired_edition_with_no_live_successor_stays_in_search
      passage(document("#{CICERO}.perseus-lat1", retired: true), "1.1", "quo usque tandem abutere")
      passage(document("#{CICERO}.perseus-lat2", withdrawn: true), "1.1", "quo usque tandem abutere")
      passage(document("#{CICERO}.perseus-lat3", retired: true), "1.1", "quo usque tandem abutere")
      rebuild!

      assert_equal ["#{CICERO}.perseus-lat1:1.1", "#{CICERO}.perseus-lat3:1.1"], search_urns("abutere")
    end

    def test_a_translation_at_the_same_citation_is_no_successor
      passage(document("#{CICERO}.perseus-lat1", retired: true), "1.1", "quo usque tandem abutere Catilina")
      passage(document("#{CICERO}.perseus-eng2", language: "eng"), "1.1", "how long Catilina")
      rebuild!

      assert_equal ["#{CICERO}.perseus-lat1:1.1"], search_urns("catilina", lang: "lat")
    end

    def test_another_work_of_the_author_is_no_successor
      passage(document("#{CICERO}.perseus-lat1", retired: true), "1.1", "quo usque tandem abutere")
      passage(document("urn:cts:latinLit:phi0474.phi037.perseus-lat2"), "1.1", "abutere alibi")
      rebuild!

      assert_includes search_urns("abutere"), "#{CICERO}.perseus-lat1:1.1"
    end

    # Outside CTS a urn carries no work.edition shape to read a successor
    # from: a retired document there is never hidden by this rule.
    def test_a_non_cts_retired_document_stays_in_search
      tamil = Nabu::Store::Source.create(slug: "dharma-tamil", name: "Tamil", adapter_class: "TestAdapter",
                                         license_class: "attribution")
      passage(document("urn:nabu:dharma:INSSII0101", language: "tam", retired: true, source: tamil),
              "1", "kōvirāja kēcari")
      passage(document("urn:nabu:dharma:INSSII0102", language: "tam", source: tamil), "1", "kōvirāja kēcari")
      rebuild!

      assert_equal ["urn:nabu:dharma:INSSII0101:1", "urn:nabu:dharma:INSSII0102:1"], search_urns("kēcari")
    end

    def test_the_retired_edition_stays_readable_by_its_address
      passage(document("#{CICERO}.perseus-lat1", retired: true), "1.1", "quo usque tandem abutere")
      passage(document("#{CICERO}.perseus-lat2"), "1.1", "quo usque tandem abutere")

      shown = Nabu::Query::Show.new(catalog: @catalog).run("#{CICERO}.perseus-lat1:1.1")
      assert_equal "quo usque tandem abutere", shown.text
    end

    # -- two live editions of one work (the reader's coverage rule) ---------

    # Livy: lat2 loads for books 1-30, which lat5 lacks, but also holds 31-45.
    # Where both hold a citation, the higher version answers; lat2 keeps
    # the books only it holds.
    def test_a_lower_live_edition_yields_the_citations_a_higher_one_holds
      lat5 = document("#{LIVY}.phi001.perseus-lat5")
      lat2 = document("#{LIVY}.phi001.perseus-lat2")
      passage(lat5, "31.1.1", "in parte laboris ac periculi")
      passage(lat2, "31.1.1", "in parte laboris ac periculi")
      passage(lat2, "1.1.1", "laboris prima pars", sequence: 1)
      rebuild!

      assert_equal ["#{LIVY}.phi001.perseus-lat2:1.1.1", "#{LIVY}.phi001.perseus-lat5:31.1.1"],
                   search_urns("laboris")
      shown = Nabu::Query::Show.new(catalog: @catalog).run("#{LIVY}.phi001.perseus-lat2:31.1.1")
      assert_equal "in parte laboris ac periculi", shown.text, "still readable by its address"
    end

    # Two English Iliads are two translators (Murray's eng3 beside Butler's
    # eng4): an equal citation names different English, so the lower one
    # keeps its citations in search, and the count agrees with the list.
    def test_a_lower_translation_by_another_translator_keeps_its_citations
      greek = greek_source
      butler = document("#{ILIAD}.perseus-eng4", language: "eng", source: greek,
                                                 metadata: { "translator" => "Samuel Butler" })
      murray = document("#{ILIAD}.perseus-eng3", language: "eng", source: greek,
                                                 metadata: { "translator" => "Augustus Taber Murray" })
      passage(butler, "1.1", "Sing, O goddess, the anger of Achilles son of Peleus")
      passage(murray, "1.1", "The wrath sing, goddess, of Peleus' son, Achilles")
      rebuild!

      expected = ["#{ILIAD}.perseus-eng3:1.1", "#{ILIAD}.perseus-eng4:1.1"]
      assert_equal expected, search_urns("goddess")
      assert_equal 2, count("goddess")
    end

    # One translator's two editions (the same "translator") are one text: the
    # lower yields where the higher holds the citation, as before; so does an
    # edition that names no translator.
    def test_a_lower_translation_by_the_same_or_an_unnamed_translator_yields
      greek = greek_source
      work = "urn:cts:greekLit:tlg0527.tlg018"
      passage(document("#{work}.perseus-eng4", language: "eng", source: greek,
                                               metadata: { "translator" => "Rainbow Missions, Inc." }),
              "1.1", "in the first year of Cyrus")
      passage(document("#{work}.perseus-eng3", language: "eng", source: greek,
                                               metadata: { "translator" => "Rainbow Missions, Inc." }),
              "1.1", "in the first year of Cyrus")
      passage(document("#{ILIAD}.perseus-eng4", language: "eng", source: greek,
                                                metadata: { "translator" => "Samuel Butler" }),
              "1.1", "the anger of Achilles")
      passage(document("#{ILIAD}.perseus-eng3", language: "eng", source: greek), "1.1", "the anger of Achilles")
      rebuild!

      assert_equal ["#{work}.perseus-eng4:1.1"], search_urns("Cyrus")
      assert_equal ["#{ILIAD}.perseus-eng4:1.1"], search_urns("anger")
    end

    # Versions compare as numbers, then a letter (grc10 above grc9, 1st1K-grc2a
    # above grc2), across slug families.
    def test_versions_compare_by_number_then_letter
      anthology = "urn:cts:greekLit:tlg7000.tlg001"
      greek = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus Greek",
                                         adapter_class: "Nabu::Adapters::Perseus", license_class: "attribution")
      passage(document("#{anthology}.perseus-grc10", language: "grc", source: greek), "1.1", "ἀνθολογία")
      passage(document("#{anthology}.perseus-grc9", language: "grc", source: greek), "1.1", "ἀνθολογία")
      passage(document("urn:cts:greekLit:tlg0086.tlg003.1st1K-grc2a", language: "grc", source: greek), "1", "πολιτεία")
      passage(document("urn:cts:greekLit:tlg0086.tlg003.opp-grc2", language: "grc", source: greek), "1", "πολιτεία")
      rebuild!

      assert_equal ["#{anthology}.perseus-grc10:1.1"], search_urns("ἀνθολογία")
      assert_equal ["urn:cts:greekLit:tlg0086.tlg003.1st1K-grc2a:1"], search_urns("πολιτεία")
    end

    # First1KGreek's higher editions are fragments or excerpts numbered on
    # their own scheme: an equal label names different text, so both answer.
    def test_first1k_greek_keeps_both_editions_under_an_equal_label
      greek = Nabu::Store::Source.create(slug: "first1k-greek", name: "First1KGreek",
                                         adapter_class: "Nabu::Adapters::First1kGreek", license_class: "attribution")
      passage(document("urn:cts:greekLit:tlg0086.tlg003.1st1K-grc2", language: "grc", source: greek), "1",
              "πολιτεία ἀποσπάσματα")
      passage(document("urn:cts:greekLit:tlg0086.tlg003.1st1K-grc1", language: "grc", source: greek), "1",
              "πολιτεία ἡ πᾶσα")
      rebuild!

      assert_equal 2, search_urns("πολιτεία").size
    end

    # Witnesses of one charter in formulae-open (lat001, lat002) are not
    # editions one supersedes: a source outside the coverage rule keeps both.
    def test_a_source_outside_the_coverage_rule_keeps_every_edition
      formulae = Nabu::Store::Source.create(slug: "formulae-open", name: "Formulae", license_class: "open",
                                            adapter_class: "Nabu::Adapters::FormulaeOpen")
      charter = "urn:cts:formulae:freising.bitterauf0883"
      passage(document("#{charter}.lat001", source: formulae), "1", "traditio villae")
      passage(document("#{charter}.lat002", source: formulae), "1", "traditio villae")
      rebuild!

      assert_equal ["#{charter}.lat001:1", "#{charter}.lat002:1"], search_urns("villae")
    end

    # -- the count agrees with the list ------------------------------------

    def count(query, **)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).count(query, **)
    end

    # The filter-free count is read from the index, which holds the retired
    # and the lower edition's copy of a citation beside the one the list
    # shows: they are checked through the catalog, so count and list agree.
    def test_the_count_leaves_out_the_copies_the_list_leaves_out
      passage(document("#{CICERO}.perseus-lat1", retired: true), "1.1", "quo usque tandem abutere")
      passage(document("#{CICERO}.perseus-lat2"), "1.1", "quo usque tandem abutere")
      lat5 = document("#{LIVY}.phi001.perseus-lat5")
      lat2 = document("#{LIVY}.phi001.perseus-lat2")
      passage(lat5, "31.1.1", "tandem in parte laboris")
      passage(lat2, "31.1.1", "tandem in parte laboris")
      passage(lat2, "1.1.1", "tandem laboris prima pars", sequence: 1)
      rebuild!

      assert_equal 3, search_urns("tandem").size
      assert_equal 3, count("tandem")
      assert_equal 3, count("tandem", lang: "lat"), "the index-side language keeps the check"
    end

    # A count over the edition-copy ceiling keeps the index count and says
    # how many of its matches lie in such sources.
    def test_past_the_copy_ceiling_the_count_says_how_many_matches_may_be_copies
      passage(document("#{CICERO}.perseus-lat1", retired: true), "1.1", "quo usque tandem abutere")
      passage(document("#{CICERO}.perseus-lat2"), "1.1", "quo usque tandem abutere")
      rebuild!

      searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)
      stub_const(Nabu::Query::Search, :COPY_CHECK_CEILING, 1) do
        assert_equal 2, searcher.count("abutere")
      end
      assert_match(/2 of these matches lie in sources that hold more than one edition/, searcher.copies_note)
    end

    # A source with no retired or lower edition is counted off the index
    # alone, as before.
    def test_a_source_without_edition_copies_is_counted_off_the_index
      formulae = Nabu::Store::Source.create(slug: "formulae-open", name: "Formulae", license_class: "open",
                                            adapter_class: "Nabu::Adapters::FormulaeOpen")
      charter = "urn:cts:formulae:freising.bitterauf0883"
      passage(document("#{charter}.lat001", source: formulae), "1", "traditio villae")
      passage(document("#{charter}.lat002", source: formulae), "1", "traditio villae")
      rebuild!

      assert_equal 2, count("villae")
    end

    def stub_const(owner, name, value)
      old = owner.const_get(name)
      owner.send(:remove_const, name)
      owner.const_set(name, value)
      yield
    ensure
      owner.send(:remove_const, name)
      owner.const_set(name, old)
    end

    def test_a_higher_edition_in_another_language_or_work_hides_nothing
      passage(document("#{CICERO}.perseus-lat1"), "1.1", "quo usque Catilina")
      passage(document("#{CICERO}.perseus-eng2", language: "eng"), "1.1", "how long Catilina")
      passage(document("urn:cts:latinLit:phi0474.phi0361.perseus-lat2"), "1.1", "quo usque Catilina")
      rebuild!

      assert_equal ["#{CICERO}.perseus-eng2:1.1", "#{CICERO}.perseus-lat1:1.1",
                    "urn:cts:latinLit:phi0474.phi0361.perseus-lat2:1.1"], search_urns("catilina")
    end
  end
end
