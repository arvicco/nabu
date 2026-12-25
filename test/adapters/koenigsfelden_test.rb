# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # koenigsfelden — Charters and Records of Königsfelden Abbey and Bailiwick
  # (Zenodo 5179361): the PAGE lines of the single-sheet charters (u17 zip)
  # and of three cartularies (kbs zip), each charter's facts from the
  # edition's TEI (all_teis zip). Document = charter or cartulary, passage =
  # line. Fixture: whole, byte-identical members of the three zips (README).
  class KoenigsfeldenTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("koenigsfelden")
    URN = "urn:nabu:koenigsfelden"
    ADAPTER = Nabu::Adapters::Koenigsfelden

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "koenigsfelden"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_discovers_charters_and_cartularies
      assert_equal %W[#{URN}:aa-0428 #{URN}:aa-0428a #{URN}:u-17-0002 #{URN}:u-17-0009 #{URN}:u-17-0409
                      #{URN}:u-17-0778], conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    # Every delivery grain beside the page is read or rejected by rule —
    # none is unrecognized.
    def test_records_tei_and_rejected_grains_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [23, 0], [skips.skipped_by_rule, skips.unrecognized]
      notes = skips.notes.join("\n")
      assert_match(%r{tei/all_teis/U-17_0002\.xml: the edition's TEI}, notes)
      assert_match(%r{AA_0428/metadata\.xml: the Transkribus document record}, notes)
      assert_match(%r{u-17_0002/mets\.xml: the export's METS}, notes)
      assert_match(%r{export_job_2002126/log\.txt: the Transkribus export log}, notes)
      assert_match(%r{tei/__MACOSX/all_teis/\._U-17_0002\.xml: macOS archive debris}, notes)
      assert_match(%r{TRAINING_TESTSET_Fricker_M3\+/metadata\.xml: a recognition training/test export}, notes)
      assert_match(%r{2001833/36936/u-17_0409/page/U-17_0409_r\.xml: a second export of the same}, notes)
      assert_match(%r{37077/u-17_0409/page/U-17_0409_r\.xml: an older Transkribus document .*36936 kept}, notes)
      assert_match(%r{u-17_0679/page/U-17_0679_v\.xml: a charter folder with no TEI file}, notes)
    end

    def test_unknown_files_are_unrecognized
      Dir.mktmpdir do |work|
        FileUtils.cp_r(File.join(FIXTURES, "."), work)
        File.write(File.join(work, "u17", "export_job_2001798", "notes.txt"), "x")
        File.write(File.join(work, "tei", "all_teis", "readme.txt"), "x")
        skips = ADAPTER.new.discovery_skips(work)
        assert_equal 2, skips.unrecognized
      end
    end

    def test_a_latin_charter_carries_its_tei_facts
      d = doc("u-17-0002")
      assert_equal "lat", d.language
      assert_equal "StAAG U.17/0002, 24. März 1291", d.title
      assert_equal({ "not_before" => 1291, "not_after" => 1291, "raw" => "24. März 1291 (when=1291-03-24)" },
                   d.metadata["date"])
      assert_equal "Säckingen", d.metadata["orig_place"]
      assert_equal "Aarau", d.metadata["holding_place"]
      assert_equal "Kaufgeschäft; Zehnt", d.metadata["keywords"]
      assert_match(/\AKonrad, Ulrich, Johannes und Wernher von Reitnau/, d.metadata["summary"])
      assert_equal "10.5281/zenodo.5179361", d.metadata["doi"]
      first = d.first
      assert_equal "#{URN}:u-17-0002:r.r1.l1", first.urn
      assert first.text.start_with?("Univˀsis ꝫ singl̄is p̄sentē lr̄am"), first.text
      assert_equal 45, d.size
      assert_equal %w[r v], d.map { |p| p.annotations["page"] }.uniq
    end

    # The edition labels all its German Frühneuhochdeutsch; the date splits
    # it: before 1350 Middle High German, after it de (the date band stages
    # it onto de:early).
    def test_german_is_coded_by_the_charters_date
      assert_equal "gmh", doc("u-17-0009").language
      assert_equal "Baden", doc("u-17-0009").metadata["orig_place"]
      assert_equal "de", doc("u-17-0778").language
      refute doc("u-17-0778").metadata.key?("orig_place"), "o.O. names no place"
      assert_equal ["gmh"], doc("u-17-0009").map(&:language).uniq
    end

    def test_the_charter_last_edited_is_kept
      d = doc("u-17-0409")
      assert_equal "36936", d.metadata["transkribus_document"]
      assert_equal 41, d.size
      assert_equal "StAAG U.17/0409, 19. Oktober 1387", d.title
    end

    def test_cartulary_lines_name_their_copy
      d = doc("aa-0428")
      assert_equal "gmh", d.language, "the dated volume's German copies (1335-1336) are Middle High German"
      assert_equal({ "not_before" => 1335, "not_after" => 1336,
                     "raw" => "1335-01-09 – 1336-12-11 (the Transkribus document record's created range)" },
                   d.metadata["date"])
      first = d.first
      assert_equal "#{URN}:aa-0428:122v.r1.l1", first.urn
      assert_equal "der swester beholfen sin, dù sin enpfli¬", first.text
      assert_equal "AA_0428_0102a", first.annotations["copy"]
      assert_equal 47, d.size
      assert_equal "StAAG AA/0428", d.metadata["shelfmark"]
    end

    def test_an_undated_cartulary_stays_undated
      d = doc("aa-0428a")
      assert_equal "de", d.language
      refute d.metadata.key?("date")
      assert_equal "copies of charters dated 1365–1404", d.metadata["copied_charters"]
      numbering = d.find { |p| p.urn.end_with?(":032.r1.l1") }
      assert_equal "AA_0428a_0461", numbering.annotations["copy"]
      assert_equal "Nummerierung_Boner", numbering.annotations["block_type"]
      paratext = d.find { |p| p.urn.end_with?(":032.r4.l1") }
      assert_nil paratext.annotations["copy"], "a line no copy cites keeps the volume's language"
      assert_equal "de", paratext.language
    end

    def test_language_codes
      adapter = ADAPTER.new
      assert_equal "lat", adapter.send(:language_code, "Latein", 1500)
      assert_equal "gmh", adapter.send(:language_code, "Frühneuhochdeutsch", 1349)
      assert_equal "de", adapter.send(:language_code, "Frühneuhochdeutsch", 1350)
      assert_equal "de", adapter.send(:language_code, "Frühneuhochdeutsch", nil)
      assert_equal "de", adapter.send(:language_code, "Latein|Frühneuhochdeutsch", 1400)
      assert_nil adapter.send(:language_code, "", 1400)
      assert_nil adapter.send(:language_code, "Französisch", 1400)
    end

    def test_fetch_takes_the_three_xml_zips_whole_under_their_pins
      calls = []
      fake = Struct.new(:sha) do
        def prepare! = nil
        def not_modified? = false
        def doomed_paths = []
        def complete! = nil
        def cleanup! = nil
      end
      adapter = ADAPTER.new(zip_fetch: lambda do |**kwargs|
        calls << kwargs
        fake.new(ADAPTER::ZIPS.values.find { |url, _| url == kwargs[:url] }.last)
      end)
      Dir.mktmpdir { |work| adapter.fetch(work) }
      assert_equal(%w[kbs_pageXML u17_pageXML all_teis], calls.map { |c| c[:url][%r{files/(\w+)\.zip}, 1] })
      assert_equal(%w[kbs u17 tei], calls.map { |c| File.basename(c[:dir]) })
      assert(calls.none? { |c| c[:url].include?("digitized_documents") })
      assert_equal Nabu::WikiFetch::USER_AGENT, calls.first[:http].headers["User-Agent"]
    end

    def test_a_changed_zip_fails_loudly
      fake = Struct.new(:sha) do
        def prepare! = nil
        def not_modified? = false
        def cleanup! = nil
      end
      adapter = ADAPTER.new(zip_fetch: ->(**_kwargs) { fake.new("0" * 64) })
      Dir.mktmpdir do |work|
        error = assert_raises(Nabu::FetchError) { adapter.fetch(work) }
        assert_match(/the deposit changed/, error.message)
      end
    end
  end
end
