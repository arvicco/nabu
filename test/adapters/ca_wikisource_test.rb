# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"

module Adapters
  # ca-wikisource: the medieval works on the Catalan Wikisource. Fixture
  # envelopes are real api.php captures (2026-12-27): three admitted pages
  # (an Ausiàs March poem transcluded by <pages index>, a Desclot chapter
  # transcluded by the {{Pàgina}} template, the opening of Pere el
  # Cerimoniós's chronicle — one 12,000-character paragraph upstream) and
  # one specimen per rejected grain (a censused exclusion, an apparatus
  # page, a chapter keyed by hand outside the scan).
  class CaWikisourceTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("ca-wikisource")

    def conformance_adapter = Nabu::Adapters::CaWikisource.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "ca-wikisource"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn.end_with?(":#{pageid}") } || flunk("#{pageid} missing")

    def envelope(pageid) = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json")))

    def test_discovery_census_counts_every_rejected_grain
      ids = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last.to_i }
      assert_equal [16_928, 24_302, 26_667], ids.sort
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [3, 0], [skips.skipped_by_rule, skips.unrecognized]
      adapter = conformance_adapter
      assert_equal :excluded, adapter.page_class(envelope(24_214)), "the 1884 editor's dedication"
      assert_equal :apparatus, adapter.page_class(envelope(24_608)), "the March table of poems"
      assert_equal :unscanned, adapter.page_class(envelope(20_507)), "Tirant ch. 163, keyed outside the scan"
      assert(skips.notes.any? { |note| note.start_with?("1 censused exclusion") })
      assert(skips.notes.any? { |note| note.start_with?("1 editorial apparatus") })
      assert(skips.notes.any? { |note| note.start_with?("1 page(s) under a work's prefix transcluding none") })
    end

    def test_an_uncensused_page_is_unrecognized_never_admitted
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "pages"))
        page = envelope(24_302).merge("title" => "Una pàgina fora del cens")
        File.write(File.join(dir, "pages", "24302.json"), JSON.generate(page))
        adapter = conformance_adapter
        assert_empty adapter.discover(dir).to_a
        skips = adapter.discovery_skips(dir)
        assert_equal [0, 1], [skips.skipped_by_rule, skips.unrecognized]
        assert_equal ["uncensused page: Una pàgina fora del cens"], skips.notes
      end
    end

    def test_the_cone_is_the_works_prefixes_and_their_scan_indexes
      cone = Nabu::Adapters::CaWikisource::CONE
      assert_includes cone[:prefixes], "Crònica de Bernat Desclot"
      assert_includes cone[:prefixes], "Tirant lo Blanch (1905)/1"
      assert_includes cone[:titles], "Historia de Valter e de la pacient Griselda"
      assert_equal 9, cone[:indexes].size
    end

    def test_veles_e_vents_reads_as_verse_in_catalan
      veles = doc(24_302)
      assert_equal "cat", veles.language
      assert(veles.passages.all? { |passage| passage.language == "cat" })
      assert(veles.passages.any? { |passage| passage.text.include?("Veles é vents han mon desig cumplir\n") })
      assert_equal "Ausiàs March", veles.metadata["author"]
      assert_equal "lyric poetry", veles.metadata.dig("facets", "genre", "value")
      assert_equal({ "levels" => { "3" => 3 }, "lowest_text_level" => 3 }, veles.metadata["proofread"])
      assert_match(/Fayos/, veles.metadata["edition"])
    end

    def test_a_pagina_template_chapter_reads_through_the_rendering
      chapter = doc(16_928)
      assert_equal "CAPITOL CI", chapter.passages.first.text
      assert(chapter.passages.any? { |passage| passage.text.start_with?("Diu lo comte que, sempre quel rey Carles") })
      assert_equal "Bernat Desclot", chapter.metadata["author"]
      assert_equal "Crònica de Bernat Desclot", chapter.metadata["work"]
    end

    def test_an_overlong_paragraph_splits_at_its_scan_page_breaks
      pere = doc(26_667)
      assert_operator pere.passages.size, :>=, 6, "one 12,000-character paragraph across six scan pages"
      assert(pere.passages.all? { |passage| passage.text.size < 4_000 })
      refute(pere.passages.any? { |passage| passage.text.include?(Nabu::Adapters::CaWikisource::PAGE_MARK) })
      assert(pere.passages.any? { |passage| passage.text.start_with?("Aquestes paraules Nos En Pere") })
    end

    def test_dates_are_the_works_composition_inside_the_old_catalan_band
      date = doc(26_667).metadata["date"]
      assert_equal [1349, 1386, "composition"], date.values_at("not_before", "not_after", "class")
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["ca-wikisource"]
      Nabu::Adapters::CaWikisource::WORKS.each do |work|
        assert_operator work.date["not_before"], :>=, 1080, work.root
        assert_operator work.date["not_after"], :<=, 1500, work.root
      end
    end

    def test_every_genre_label_is_folded
      folded = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__))
                   .dig("sources", "ca-wikisource", "map")
      Nabu::Adapters::CaWikisource::WORKS.map(&:genre).uniq.each do |genre|
        assert folded.key?(genre), "#{genre} not folded"
      end
    end
  end
end
