# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"

module Adapters
  # it-wikisource: four Old Italian works on the Italian Wikisource.
  # Fixture envelopes are real api.php captures (2027-01-01): four
  # admitted pages (a Decameron novella transcluded from Massera's scans,
  # a Milione chapter, the first poem of Petrarch's Canzoniere with its
  # verse numbers, a Lentini sonnet of doubtful attribution) and one
  # specimen per rejected grain (a work's root, a Decameron day page,
  # Massera's note).
  class ItWikisourceTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("it-wikisource")
    ADAPTER = Nabu::Adapters::ItWikisource

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "it-wikisource"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn.end_with?(":#{pageid}") } || flunk("#{pageid} missing")

    def envelope(pageid) = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json")))

    def test_discovery_census_counts_every_rejected_grain
      ids = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last.to_i }
      assert_equal [1721, 2278, 11_397, 60_611], ids.sort
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 3, skips.skipped_by_rule
      assert_equal(["non-corpus file: manifest.yml"], skips.notes.grep(/non-corpus/),
                   "the fixture sentinel's file only")
      adapter = conformance_adapter
      assert_equal :excluded, adapter.page_class(envelope(1713)), "the Decameron's root"
      assert_equal :excluded, adapter.page_class(envelope(1715)), "the first day's title leaf and rubrics"
      assert_equal :apparatus, adapter.page_class(envelope(525_667)), "Massera's Nota"
      assert(skips.notes.any? { |note| note.start_with?("2 censused exclusion") })
      assert(skips.notes.any? { |note| note.start_with?("1 editorial apparatus") })
    end

    def test_the_cone_is_the_four_works_and_every_day_page_is_excluded
      assert_equal ["Decameron", "Milione", "Canzoniere (Rerum vulgarium fragmenta)", "Poesie (Giacomo da Lentini)"],
                   ADAPTER::CONE[:prefixes]
      days = ADAPTER::EXCLUDED_TITLES.keys.grep(%r{\ADecameron/Giornata })
      assert_equal 10, days.size
    end

    def test_a_decameron_novella_reads_through_the_scan_rendering
      novella = doc(1721)
      assert_equal "ita", novella.language
      assert_equal "Melchisedech giudeo con una novella di tre anella cessa un gran pericolo dal Saladino " \
                   "apparecchiatogli.", novella.passages.first.text
      refute(novella.passages.any? { |passage| passage.text == "[III]" }, "the edition's numeral is numbering")
      assert_equal "Giovanni Boccaccio", novella.metadata["author"]
      assert_match(/Massera.*Laterza, 1927/, novella.metadata["edition"])
      assert_equal "100%", novella.metadata["proofread"]
      assert_equal "index: Boccaccio - Decameron I.djvu", novella.metadata["base_edition"]
    end

    def test_verse_numbers_never_glue_onto_the_verse
      sonnet = doc(2278)
      assert_equal "Voi ch’ascoltate in rime sparse il suono", sonnet.passages.first.text.lines.first.chomp
      assert_includes sonnet.passages[1].text, "del vario stile in ch’io piango et ragiono\n"
      refute(sonnet.passages.any? { |passage| passage.text.match?(/\p{L}\d|^\d/) })
      assert_equal "Francesco Petrarca", sonnet.metadata["author"]
      assert_equal "75%", sonnet.metadata["proofread"]
      assert_match(/not named/, sonnet.metadata["edition"])
    end

    def test_a_doubtful_attribution_rides_as_the_wiki_states_it
      poem = doc(60_611)
      assert_equal "Giacomo da Lentini", poem.metadata["author"]
      assert_match(/\Adoubtful/, poem.metadata["attribution"])
      assert poem.passages.first.text.start_with?("Guardando basalisco velenoso\n")
      assert_nil doc(11_397).metadata["attribution"]
    end

    def test_dates_are_the_works_composition_inside_the_old_italian_band
      date = doc(11_397).metadata["date"]
      assert_equal [1298, 1320, "composition"], date.values_at("not_before", "not_after", "class")
      assert_match(/Genoa/, doc(11_397).metadata["place"])
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["it-wikisource"]
      ADAPTER::WORKS.each do |work|
        assert_operator work.date["not_before"], :>=, 960, work.root
        assert_operator work.date["not_after"], :<=, 1400, work.root
        assert ADAPTER.new.pre_modern?("#{work.root}/x", ""), "#{work.root}: held whatever its edition"
      end
    end
  end
end
