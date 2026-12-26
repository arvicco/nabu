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
                                          adapter_class: "TestAdapter", license_class: "attribution")
    end

    def teardown
      @fulltext.disconnect
    end

    def document(urn, language: "lat", retired: false, withdrawn: false, source: @latin)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "t", language: language,
                                   content_sha256: "x", revision: 1, retired_upstream: retired,
                                   withdrawn: withdrawn)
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
  end
end
