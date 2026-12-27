# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::CitedBy: the dictionary entries whose citations point at
  # one passage — the read page's "cited in dictionaries". A citation
  # points at a passage when the entry's own citation list resolves it
  # there (Query::Define's resolution, the one rule): the exact citation,
  # the classical book.chapter.section fallback, a quarter-verse of a
  # verse edition; and the original-language edition before a
  # translation, so a translation's line is not claimed by a citation of
  # the work.
  class CitedByTest < Minitest::Test
    include StoreTestDB

    ILIAD = "urn:cts:greekLit:tlg0012.tlg001"
    ILIAD_GRC = "#{ILIAD}.perseus-grc2".freeze
    ILIAD_ENG = "#{ILIAD}.perseus-eng4".freeze
    CICERO = "urn:cts:latinLit:phi0474.phi055"
    CICERO_LAT = "#{CICERO}.perseus-lat1".freeze
    RIGVEDA = "urn:nabu:gretil:rv"

    def setup
      @catalog = store_test_db
      @texts = Nabu::Store::Source.create(slug: "texts", name: "Texts", adapter_class: "TestAdapter",
                                          license_class: "open", enabled: true)
      @lexica = Nabu::Store::Source.create(slug: "lexica", name: "Lexica", adapter_class: "TestAdapter",
                                           license_class: "attribution", enabled: true)
      document(ILIAD_GRC, "grc", %w[1.1 1.2])
      document(ILIAD_ENG, "eng", %w[1.1 1.2])
      document(CICERO_LAT, "lat", %w[1.4 1.5])
      document(RIGVEDA, "san", %w[5.086.05a 5.086.05c])
      @lsj = dictionary("lsj", "A Greek-English Lexicon", "grc")
      @ls = dictionary("lewis-short", "A Latin Dictionary", "lat")
      @mw = dictionary("mw", "A Sanskrit-English Dictionary", "san")
    end

    def document(urn, language, suffixes)
      row = Nabu::Store::Document.create(source_id: @texts.id, urn: urn, title: urn.split(":").last,
                                         language: language, content_sha256: "x", revision: 1)
      suffixes.each_with_index do |suffix, index|
        Nabu::Store::Passage.create(document_id: row.id, urn: "#{urn}:#{suffix}", sequence: index,
                                    language: language, text: suffix, text_normalized: suffix,
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
    end

    def dictionary(slug, title, language)
      @catalog[:dictionaries].insert(source_id: @lexica.id, slug: slug, title: title, language: language)
    end

    def entry(dictionary_id, headword, citations)
      id = @catalog[:dictionary_entries].insert(
        dictionary_id: dictionary_id, urn: "urn:nabu:dict:#{dictionary_id}:#{headword}", entry_id: headword,
        key_raw: headword, headword: headword, headword_folded: headword, gloss: "#{headword} gloss",
        body: headword, content_sha256: "x"
      )
      citations.each_with_index do |(work, citation), seq|
        @catalog[:dictionary_citations].insert(dictionary_entry_id: id, seq: seq, urn_raw: "#{work}:#{citation}",
                                               cts_work: work, citation: citation, label: "#{work} #{citation}")
      end
      "urn:nabu:dict:#{dictionary_id}:#{headword}"
    end

    def cited_by(urn, **)
      Nabu::Query::CitedBy.new(catalog: @catalog).run(urn, **)
    end

    def test_an_entry_citing_the_line_is_found_and_one_citing_another_line_is_not
      wrath = entry(@lsj, "μῆνις", [[ILIAD, "1.1"]])
      entry(@lsj, "ἄειδω", [[ILIAD, "1.2"]])

      result = cited_by("#{ILIAD_GRC}:1.1")
      assert_equal [wrath], result.entries.map(&:urn)
      assert_equal 1, result.total
      found = result.entries.first
      assert_equal ["μῆνις", "lsj", "A Greek-English Lexicon", "grc", "attribution"],
                   [found.headword, found.dictionary, found.dictionary_title, found.language, found.license_class]
      assert_equal "#{ILIAD} 1.1", found.label
    end

    def test_a_citation_of_the_work_points_at_the_original_not_at_a_translation
      entry(@lsj, "μῆνις", [[ILIAD, "1.1"]])

      assert_empty cited_by("#{ILIAD_ENG}:1.1").entries
    end

    # The citation resolves to one edition (the first in urn order), but it
    # cites the line, and another edition in the same language holds the
    # same line at the same citation: both show it.
    def test_a_citation_of_the_work_points_at_the_line_in_every_edition_of_its_language
      document("#{ILIAD}.cllg-grc1", "grc", %w[1.1 1.2])
      wrath = entry(@lsj, "μῆνις", [[ILIAD, "1.1"]])

      assert_equal [wrath], cited_by("#{ILIAD}.cllg-grc1:1.1").entries.map(&:urn)
      assert_equal [wrath], cited_by("#{ILIAD_GRC}:1.1").entries.map(&:urn)
      assert_empty cited_by("#{ILIAD_ENG}:1.1").entries
    end

    def test_the_classical_chapter_section_citation_points_at_the_book_section_line
      officium = entry(@ls, "officium", [[CICERO, "1.2.4"]])

      assert_equal [officium], cited_by("#{CICERO_LAT}:1.4").entries.map(&:urn)
      assert_empty cited_by("#{CICERO_LAT}:1.5").entries
    end

    def test_a_verse_citation_points_at_its_first_quarter_verse
      agni = entry(@mw, "agni", [[RIGVEDA, "5.086.05"]])

      assert_equal [agni], cited_by("#{RIGVEDA}:5.086.05a").entries.map(&:urn)
      assert_empty cited_by("#{RIGVEDA}:5.086.05c").entries
    end

    def test_an_entry_citing_the_line_twice_is_listed_once
      wrath = entry(@lsj, "μῆνις", [[ILIAD, "1.1"], [ILIAD, "1.1"]])

      assert_equal [wrath], cited_by("#{ILIAD_GRC}:1.1").entries.map(&:urn)
    end

    def test_the_list_is_bounded_and_counts_them_all
      3.times { |index| entry(@lsj, "λέξις#{index}", [[ILIAD, "1.1"]]) }

      result = cited_by("#{ILIAD_GRC}:1.1", limit: 2)
      assert_equal 2, result.entries.size
      assert_equal 3, result.total
    end

    def test_an_address_that_is_no_passage_has_no_citations
      assert_empty cited_by(ILIAD_GRC).entries
      assert_empty cited_by("urn:nabu:nowhere:1").entries
    end

    def test_a_catalogue_without_dictionaries_answers_empty
      @catalog.drop_table(:dictionary_citations)

      assert_empty cited_by("#{ILIAD_GRC}:1.1").entries
    end
  end
end
