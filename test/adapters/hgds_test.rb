# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"

module Adapters
  # hgds — the Old Hungarian codices of the HGDS project as HistCorp packs
  # them (Zenodo 10017218, hungarian-HGDS-all.zip). Grain: document = one
  # codex (HGDS/txt/<date>-<sigle>_orig.txt), passage = one sentence line,
  # cited by its physical line number; the hand-normalized spelling rides
  # as annotation "normalized" where the norm file aligns. Fixture: four
  # codices whole, plus one specimen per rejected grain (tok, anno,
  # norm/experiments).
  class HgdsTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("hgds")
    URN = "urn:nabu:hgds"

    def conformance_adapter = Nabu::Adapters::Hgds.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "hgds"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(sigle) = documents.find { |d| d.urn == "#{URN}:#{sigle}" } || flunk("#{sigle} missing")

    def test_discovers_one_document_per_codex_keyed_by_its_sigle
      assert_equal %W[#{URN}:BirkK #{URN}:KrizaK #{URN}:MarTor #{URN}:MiskTor],
                   conformance_adapter.discover(FIXTURES).map(&:id).sort
    end

    def test_rejected_grains_are_counted_skips_never_documents
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 3, skips.skipped_by_rule, "one tok, one anno, one experiments specimen"
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("tok") })
      assert(skips.notes.any? { |note| note.include?("anno") })
      assert(skips.notes.any? { |note| note.include?("experiments") })
    end

    def test_every_sentence_line_after_the_header_is_a_passage_cited_by_its_line
      d = doc("MiskTor")
      assert_equal "hu", d.language
      assert_equal 41, d.passages.size
      first = d.passages.first
      assert_equal "#{URN}:MiskTor:44", first.urn
      assert first.text.start_with?("{1r} es zúuedben monǵad , Oh azoń-@@om maria"),
             "the editorial marks stay verbatim"
      assert_equal 372, doc("KrizaK").passages.size
      assert_equal 31, doc("MarTor").passages.size
    end

    def test_the_folio_in_force_and_the_folios_opened_inside_a_sentence_ride_as_annotations
      d = doc("MiskTor")
      assert_equal "1r", d.passages.first.annotations["folio"]
      refute d.passages.first.annotations.key?("folio_breaks")
      line47 = d.passages.find { |p| p.urn == "#{URN}:MiskTor:47" }
      assert_equal "1r", line47.annotations["folio"]
      assert_equal ["1v"], line47.annotations["folio_breaks"]
      line48 = d.passages.find { |p| p.urn == "#{URN}:MiskTor:48" }
      assert_equal "1v", line48.annotations["folio"]
      refute doc("MarTor").passages.first.annotations.key?("folio"), "{a} is no folio locus"
    end

    def test_an_aligned_norm_file_rides_sentence_by_sentence
      line47 = doc("MiskTor").passages.find { |p| p.urn == "#{URN}:MiskTor:47" }
      assert line47.annotations["normalized"].start_with?("ó jó mesterünk áldott Jézus , ártatlan bárány")
      assert(doc("MiskTor").passages.all? { |p| p.annotations["normalized"] })
    end

    def test_a_misaligned_norm_file_is_not_attached_and_says_why
      d = doc("BirkK")
      assert_equal 160, d.passages.size
      assert(d.passages.none? { |p| p.annotations.key?("normalized") })
      assert_equal({ "txt_sentences" => 160, "norm_sentences" => 161,
                     "reason" => "sentence counts differ — the layer would misalign" },
                   d.metadata["normalized_skipped"])
      refute doc("KrizaK").metadata.key?("normalized_skipped"), "no norm file is no skip"
    end

    def test_header_fields_become_metadata_and_dates
      d = doc("BirkK")
      assert_equal "Birk Codex", d.title
      meta = d.metadata
      assert_equal "BirkK", meta["sigle"]
      assert_equal "1474-BirkK", meta["file_stem"]
      assert_equal "4,490", meta["words"]
      assert_equal "codices", meta["genre"]
      assert_match(/Birk-kódex 1474/, meta["edition"])
      assert_equal({ "not_before" => 1474, "not_after" => 1474, "raw" => "1474" }, meta["date"])
      assert_equal({ "not_before" => 1532, "not_after" => 1532, "raw" => "1532" }, doc("KrizaK").metadata["date"])
      refute meta.key?("upstream_title")
    end

    def test_century_phrases_band_by_thirds
      assert_equal({ "not_before" => 1467, "not_after" => 1533, "raw" => "turn of the 15th and 16th centuries" },
                   doc("MarTor").metadata["date"])
    end

    def test_date_forms_the_47_headers_carry
      adapter = conformance_adapter
      assert_equal({ "not_before" => 1492, "not_after" => 1494, "raw" => "1492--1494" },
                   adapter.send(:date_for, "1492--1494"))
      assert_equal({ "not_after" => 1508, "raw" => "before 1508" }, adapter.send(:date_for, "before 1508"))
      assert_equal [1434, 1467],
                   adapter.send(:date_for, "middle of the 15th century").values_at("not_before", "not_after")
      assert_nil adapter.send(:date_for, "some day")
    end

    def test_the_two_upstream_title_slips_are_corrected_from_the_projects_own_list
      assert_equal({ "ErsK" => "Érsekújvár Codex", "PeerK" => "Peer Codex" }, Nabu::Adapters::Hgds::TITLE_ERRATA)
    end
  end
end
