# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # e-ndp — the e-NDP ground truth of the chapter registers of Notre-Dame
  # of Paris (Zenodo 7575693): hand-keyed PAGE pages sampled from AN LL
  # 105–128. Document = register, passage = line cited <page>.r<r>.l<n>.
  # Fixture: five real PAGE members of the deposit's zip, byte-identical —
  # one per way the deposit names a page (FRAN_0393_<n>_L ×2 in LL 105,
  # <n>_Main_frame in LL 108A, <n>_Left in LL 125, LL123_<n>_Right) — and
  # desktop.ini, the rejected Windows-debris grain.
  class ENdpTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("e-ndp")
    URN = "urn:nabu:e-ndp"
    ADAPTER = Nabu::Adapters::ENdp
    PAGES = File.join("HTR_Ground-Truth", "page_xml")

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "e-ndp"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def passage(key, citation) = doc(key).find { |p| p.urn == "#{URN}:#{key}:#{citation}" } || flunk(citation)

    def test_discovers_one_document_per_register
      assert_equal %W[#{URN}:ll-105 #{URN}:ll-108a #{URN}:ll-123-124 #{URN}:ll-125],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_the_register_is_read_from_the_image_run_or_the_name_pattern
      assert_equal "ll-105", ADAPTER.register_of("FRAN_0393_09141_L")
      assert_equal "ll-106b", ADAPTER.register_of("FRAN_0393_00016_L")
      assert_equal "ll-111", ADAPTER.register_of("FRAN_0393_01933_L"), "the volume table's \"0933\" read 01933"
      assert_equal "ll-127-128", ADAPTER.register_of("FRAN_0393_14483_L")
      assert_equal "ll-108a", ADAPTER.register_of("0003_Main_frame")
      assert_equal "ll-125", ADAPTER.register_of("0001_Left")
      assert_equal "ll-125", ADAPTER.register_of("0020_Right")
      assert_equal "ll-123-124", ADAPTER.register_of("LL123_0004_Right")
      assert_nil ADAPTER.register_of("FRAN_0393_07934_L"), "the one number no register's run holds"
    end

    def test_the_image_runs_tile_without_overlap
      runs = ADAPTER::RUNS.values.sort_by(&:first)
      runs.each_cons(2) { |a, b| assert_operator a.last, :<, b.first }
      assert_equal 26, ADAPTER::MANUSCRIPTS.size, "the record's 26 registers"
    end

    def test_desktop_ini_is_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(/desktop\.ini: Windows folder debris/, skips.notes.join("\n"))
    end

    def test_images_are_skipped_by_rule_and_unknown_pages_are_unrecognized
      Dir.mktmpdir do |work|
        FileUtils.cp_r(File.join(FIXTURES, "."), work)
        FileUtils.mkdir_p(File.join(work, "HTR_Ground-Truth", "images"))
        File.write(File.join(work, "HTR_Ground-Truth", "images", "FRAN_0393_09141_L.jpg"), "jpg")
        page = File.read(File.join(work, PAGES, "FRAN_0393_09141_L.xml"))
        File.write(File.join(work, PAGES, "FRAN_0393_07934_L.xml"), page)
        File.write(File.join(work, PAGES, "notes.txt"), "x")
        skips = conformance_adapter.discovery_skips(work)
        assert_equal [2, 2], [skips.skipped_by_rule, skips.unrecognized]
        notes = skips.notes.join("\n")
        assert_match(/FRAN_0393_09141_L\.jpg: page image/, notes)
        assert_match(/FRAN_0393_07934_L\.xml: no register's image run/, notes)
        assert_match(/notes\.txt: not a PAGE file/, notes)
      end
    end

    def test_lines_become_passages_with_abbreviations_resolved
      d = doc("ll-125")
      assert_equal "lat", d.language
      number = passage("ll-125", "0001-left.r1.l1")
      assert_equal "260.", number.text
      assert_equal({ "page" => "0001_Left", "line_id" => "r1l1", "block_id" => "r1",
                     "block_type" => "numérotation" }, number.annotations)
      assert_equal "Lunedi sexta mensis augusti anno nonagesimo", passage("ll-125", "0001-left.r7.l1").text
      assert_equal 66, d.size
      assert_equal (0...d.size).to_a, d.map(&:sequence)
    end

    def test_a_register_gathers_its_pages_in_natural_order
      d = doc("ll-105")
      assert_equal %w[FRAN_0393_09141_L FRAN_0393_09488_L], d.map { |p| p.annotations["page"] }.uniq
      assert_equal "Anno xxviii°. die mercurii post festum beati Mathei capitulantibus",
                   passage("ll-105", "fran-0393-09141-l.r1.l2").text
      assert_equal 77, d.size
    end

    def test_every_typed_line_and_every_untyped_line_is_kept
      assert_equal 290, documents.sum(&:size), "the five pages' 290 TextLines, none empty"
      assert_equal 81, doc("ll-108a").size
      assert_equal 66, doc("ll-123-124").size
    end

    def test_register_axes_ride_metadata
      ll108a = doc("ll-108a")
      assert_equal({ "not_before" => 1392, "not_after" => 1394, "raw" => "1392-1394" }, ll108a.metadata["date"])
      assert_equal "Archives nationales, LL 108A", ll108a.metadata["shelfmark"]
      assert_equal "Paris", ll108a.metadata["orig_place"]
      assert_equal "Paris", ll108a.metadata["holding_place"]
      assert_equal "Registres capitulaires de Notre-Dame de Paris", ll108a.metadata["works"]
      assert_equal "10.5281/zenodo.7575693", ll108a.metadata["doi"]
      assert_match(/two rounds/, ll108a.metadata["transcription"])
      assert_equal "Registre capitulaire de Notre-Dame de Paris, AN LL 108A, 1392–1394", ll108a.title
      late = ADAPTER::MANUSCRIPTS.find { |m| m.key == "ll-127-128" }
      assert_equal [1497, 1504], [late.date["not_before"], late.date["not_after"]]
    end

    def test_keep_takes_the_page_xml_folder_only
      assert ADAPTER.keep?("HTR_Ground-Truth/page_xml/FRAN_0393_09141_L.xml")
      assert ADAPTER.keep?("HTR_Ground-Truth/page_xml/desktop.ini"), "inside the coalesced run"
      refute ADAPTER.keep?("HTR_Ground-Truth/images/FRAN_0393_09141_L.jpg")
      refute ADAPTER.keep?("images_docs/GT-layout_list.txt")
      refute ADAPTER.keep?("HTR_Ground-Truth/page_xml/")
    end

    def test_fetch_reads_the_page_run_by_one_coalesced_range_with_the_directory_pin
      calls = []
      fake = Struct.new(:result, :doomed_paths) do
        def prepare! = nil
        def not_modified? = false
        def complete! = nil
      end
      adapter = ADAPTER.new(range_fetch: lambda do |**kwargs|
        calls << kwargs
        fake.new(Nabu::ZipRangeFetch::Result.new(sha: ADAPTER::DIRECTORY_SHA256, size: 1, kept: 513, skipped: 516,
                                                 atticked: [], not_modified: false), [])
      end)
      Dir.mktmpdir do |work|
        assert_match(/513 members kept by Range, 516 never read/, adapter.fetch(work).notes)
      end
      assert_equal([ADAPTER::ZIP_URL], calls.map { |c| c[:url] })
      assert calls.first[:coalesce]
      assert_equal 10, calls.first[:pace_seconds], "Zenodo: one request at a time, 10 seconds apart"
      assert_equal Nabu::WikiFetch::USER_AGENT, calls.first[:http].headers["User-Agent"]
    end

    def test_a_changed_deposit_directory_fails_loudly
      fake = Struct.new(:result) do
        def prepare! = nil
      end
      adapter = ADAPTER.new(range_fetch: lambda do |**_kwargs|
        fake.new(Nabu::ZipRangeFetch::Result.new(sha: "0" * 64, size: 1, kept: 1, skipped: 0, atticked: [],
                                                 not_modified: false))
      end)
      Dir.mktmpdir do |work|
        assert_match(/the deposit changed/, assert_raises(Nabu::FetchError) { adapter.fetch(work) }.message)
      end
    end
  end
end
