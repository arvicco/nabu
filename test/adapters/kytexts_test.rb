# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"

module Adapters
  # kytexts — Kolyma Yukaghir Texts (Nagasaki 2015, 2023; CC0): 35 glossed
  # narratives recorded 1997–2007, one tab-separated table of sentences
  # (KYT_all.csv) plus the text list (metadata.txt). Grain: document = one
  # text, passage = one sentence; the Latin transcription is the passage
  # text, the segmentation, gloss, Cyrillic line and the three translations
  # ride as annotations. Fixture: three real texts cut whole from the table
  # (see test/fixtures/kytexts/README.md).
  class KytextsTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("kytexts")

    def conformance_adapter = Nabu::Adapters::Kytexts.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "kytexts"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(id) = documents.find { |d| d.urn == "urn:nabu:kytexts:#{id}" } || flunk("#{id} missing")

    def test_manifest_is_cc0_open
      manifest = Nabu::Adapters::Kytexts.manifest
      assert_equal "kytexts", manifest.id
      assert_equal "open", manifest.license_class
      assert_includes manifest.license, "CC0 1.0 Universal"
    end

    def test_discovers_one_document_per_text_in_table_order
      assert_equal %w[urn:nabu:kytexts:shag19970727t2_01 urn:nabu:kytexts:shag20021022t4_17
                      urn:nabu:kytexts:sav20060829t2_28],
                   conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_sentences_become_passages_with_the_interlinear_layers
      d = doc("sav20060829t2_28")
      assert_equal "yux", d.language
      assert_equal 9, d.passages.size
      first = d.passages.first
      assert_equal "#{d.urn}:s1", first.urn
      assert_equal "ō met lebie!", first.text
      assert_equal "ō met lebie!", first.annotations["segmentation"]
      assert_equal "INTJ 1SG land", first.annotations["gloss"]
      assert_equal "Оо мэт лэбиэ!", first.annotations["cyrillic"]
      assert_equal "О-о, моя Земля!", first.annotations["translation_ru"]
      assert_equal "Oh, my land!", first.annotations["translation_en"]
      assert_equal "おお、わたしの大地よ。", first.annotations["translation_ja"]
      assert_equal "91(28.1)", first.annotations["nagasaki_2015"]
      assert_equal "#{d.urn}:s9", d.passages.last.urn
    end

    def test_russian_code_switches_ride_verbatim
      last = doc("shag19970727t2_01").passages.last
      assert_equal "kakoj_malen'kij_da?", last.text
      assert_equal "so.small.huh?(Rus.)", last.annotations["gloss"]
    end

    def test_text_list_supplies_title_speaker_recording_date_and_village
      d = doc("sav20060829t2_28")
      assert_equal "Met lebie (Моя земля / My Land)", d.title
      meta = d.metadata
      assert_equal "28", meta["text_number"]
      assert_equal "Akulina Vasil'evna Sleptsova", meta["speaker"]
      assert_equal({ "not_before" => 2006, "not_after" => 2006, "raw" => "Recorded on 29 August 2006" }, meta["date"])
      assert_equal "Nelemnoe", meta["place"]
      assert_equal "the Sakha Republic (Yakutia)", meta["region"]
    end

    def test_a_session_id_disagreeing_with_the_stated_date_widens_the_envelope
      # Text 17's id names a 2002-10-22 session; the text list says it was
      # recorded on 16 August 2003 (the date of text 18). Both are upstream
      # claims: the envelope covers both years, the raw keeps the prose.
      meta = doc("shag20021022t4_17").metadata
      assert_equal({ "not_before" => 2002, "not_after" => 2003, "raw" => "Recorded on 16 August 2003" }, meta["date"])
      assert_equal "2002-10-22", meta["session_date"]
      assert_equal "Kolymskoe", meta["place"]
      assert_equal "the Magadan Region", meta["region"]
    end

    def test_fetch_is_a_sparse_clone_without_the_book_pdfs
      captured = nil
      adapter = Nabu::Adapters::Kytexts.new
      adapter.define_singleton_method(:git_fetch!) { |**kw| captured = kw }
      adapter.fetch("/nonexistent")
      assert_equal "https://github.com/kytexts/kytexts.github.io", captured[:repo_url]
      assert_equal %w[KYT_all.csv metadata.txt KYT_all_sf.txt LICENSE README.md], captured[:sparse]
    end

    def test_the_sfm_rendering_is_a_rejected_grain
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule
      assert_match(/KYT_all_sf\.txt/, skips.notes.join)
    end
  end
end
