# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"

module Adapters
  # barhebraeus: the Open Seforim OCR of Barhebraeus's Chronography (Bedjan
  # 1890). Fixtures: three whole page files and one rejected-grain
  # specimen (the visual-order Kraken output), from tag v2026.11.23.
  class BarhebraeusTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("barhebraeus")

    def conformance_adapter = Nabu::Adapters::Barhebraeus.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "barhebraeus"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(page) = documents.find { |d| d.urn.end_with?(format(":p%03d", page)) } || flunk("p#{page} missing")

    def test_one_document_per_page_file_and_the_rejected_grain_skips
      assert_equal(%w[p001 p128 p599], documents.map { |d| d.urn.split(":").last })
      assert_equal([1, 128, 599], documents.map { |d| d.metadata["page"] })
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(/kraken/, skips.notes.first)
    end

    def test_every_ocr_line_is_a_passage_verbatim
      preface = doc(1)
      assert_equal 17, preface.passages.size
      assert preface.passages.first.text.start_with?("ܟܲܕ݂ ܠܬܲܥܕܝܼܪܘܼܬ݂ܵܐ")
      assert_equal "syc", preface.passages.first.language
      assert_equal "1", preface.passages.first.annotations["line"]
    end

    def test_bare_numbers_are_marked_never_trusted_as_page_numbers
      pilot = doc(128)
      assert_equal({ "line" => "1", "kind" => "number" }, pilot.passages.first.annotations)
      assert_equal "128", pilot.passages.first.text
      last = doc(599)
      assert_equal "509", last.passages.first.text, "the last page's number, misread, kept as read"
      assert_equal 599, last.metadata["page"]
    end

    def test_every_document_states_its_text_quality
      documents.each do |document|
        assert_match(/\Auncorrected machine reading: Kraken 7\.1\.1/, document.metadata["text_quality"])
        assert_match(/55 of 58 words \(95%\)/, document.metadata["text_quality"])
      end
    end

    def test_date_place_and_edition_feed_the_axes
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["barhebraeus"]
      meta = doc(128).metadata
      assert_equal [1264, 1286, "composition"], meta["date"].values_at("not_before", "not_after", "class")
      assert_match(/\AMaragha/, meta["place"])
      assert_match(/\APaul Bedjan/, meta["base_edition"])
      assert_equal "chronicle", meta.dig("facets", "genre", "value")
    end

    def test_the_registry_row_waits_unwired
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["barhebraeus"]
      assert_equal Nabu::Adapters::Barhebraeus, entry.adapter_class
      assert entry.wired, "wired after the verified first sync of 2026-12-26"
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "barhebraeus", name: "Barhebraeus",
                                          adapter_class: "Nabu::Adapters::Barhebraeus", license_class: "attribution")
      load = lambda {
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      }
      assert_equal 3, load.call.added
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      load.call
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
