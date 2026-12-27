# frozen_string_literal: true

require "json"
require "test_helper"
require "support/adapter_conformance"

module Adapters
  # pmh — Portugaliae Monumenta Historica, Leges et Consuetudines I (1856)
  # as the archive.org scan, one document per volume, page grain over the
  # hOCR derivative pair (the IaScanShelf mechanics, tested in full by
  # slavistics_pd_test.rb). Fixture: the volume's own pair cut to five real
  # pages (the title page, the forais section title, the first foral, and
  # the two pages of the Viana foral of 1258), every other page an empty
  # span — plus census/, trimmed archive.org metadata responses pinning one
  # specimen per REJECTED grain.
  class PmhTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("pmh")
    URN = "urn:nabu:pmh"
    KLASS = Nabu::Adapters::Pmh

    def conformance_adapter = KLASS.new(delay: 0)
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "pmh"

    def document
      @document ||= conformance_adapter.parse(conformance_adapter.discover(FIXTURES).first)
    end

    def page(ordinal) = document.passages.find { |p| p.urn == "#{URN}:leges-1:#{ordinal}" }

    def specimen(identifier) = JSON.parse(File.read(File.join(FIXTURES, "census", "#{identifier}.json")))

    def test_discovers_the_leges_volume
      assert_equal ["#{URN}:leges-1"], conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_pages_keep_the_scan_ordinal
      assert_equal([13, 365, 382, 724, 725], document.passages.map { |p| p.annotations["hocr_page"] })
      assert_includes page(13).text, "LEGES ET CONSVETVDINES VOLVMEN I"
      assert_includes page(365).text, "FORAES NUNCUPATAE"
      assert(document.passages.all? { |p| p.language == "lat" })
    end

    # The Viana foral: Afonso III founds the town at the mouth of the Lima
    # and names it, dated at Guimarães on 18 June, era 1296 (= 1258).
    def test_the_viana_charter_of_1258_reads_on_its_pages
      assert_includes page(724).text, "1258-1262"
      assert_includes page(724).text, "Hujus foralis in Lib. i Donationum Alphonsi III exemplaria duo"
      assert_includes page(725).text, "cui popule de nouo inpono nomen Viana"
    end

    def test_volume_metadata_declares_edition_date_and_ocr
      meta = document.metadata
      assert_equal "Portugaliae Monumenta Historica: Leges et Consuetudines, vol. I", meta["title"]
      assert_equal({ "not_before" => 1856, "not_after" => 1856, "raw" => "1856", "class" => "edition" },
                   meta["date"])
      assert_equal "portugaliaemonumentahistoricalegv1", meta["ia_identifier"]
      assert_equal "uncorrected-ocr", meta["text_nature"]
      assert_includes meta["ocr_note"], "Google scan"
      assert_equal 982, meta["hocr_pages"]
      assert_nil meta["place"], "the imprint is the printing place, never a place claim"
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["pmh"]
    end

    def test_census_accepts_the_whole_volume_and_rejects_the_other_grains_by_rule
      assert_equal "eligible", KLASS.census_verdict(specimen("portugaliaemonumentahistoricalegv1"))
      assert_equal "no_hocr", KLASS.census_verdict(specimen("portugaliaemonumentahistoricalegv2"))
      assert_equal "folder_upload",
                   KLASS.census_verdict(specimen("portugaliae-monumenta-historica-leges-vol-1-fasc-2"))
      not_leges = { "metadata" => { "title" => "Portugaliae Monumenta Historica Scriptores Vol 1 Fasc 3" },
                    "files" => [] }
      assert_equal "not_the_work", KLASS.census_verdict(not_leges)
    end

    def test_the_census_items_are_eligible_identifiers
      assert_equal ["portugaliaemonumentahistoricalegv1"], KLASS::ITEMS.map(&:identifier)
      assert_equal "lat", KLASS::ITEMS.first.language
    end
  end
end
