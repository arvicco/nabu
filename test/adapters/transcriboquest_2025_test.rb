# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # transcriboquest-2025 — TranscriboQuest 2025, Medieval Vernacular
  # Religious Texts (Zenodo 17062963): hand-keyed ALTO pages of seven
  # manuscripts, each in its own language. Document = manuscript, passage =
  # line cited <page>.l<n>. Fixture: five real members of the deposit's zip,
  # byte-identical — three ALTO pages (RIA 23 E 25 p. 5, BnF fr. 818 f. 29,
  # KB A 110 st_bar_2), two METS files, README.md — and one __MACOSX
  # resource fork, the rejected archive-debris grain.
  class Transcriboquest2025Test < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("transcriboquest-2025")
    URN = "urn:nabu:transcriboquest-2025"
    ADAPTER = Nabu::Adapters::Transcriboquest2025
    DATA = File.join("TranscriboQuest25_MedVernacReligio", "data")

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "transcriboquest-2025"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def passage(key, citation) = doc(key).find { |p| p.urn == "#{URN}:#{key}:#{citation}" } || flunk(citation)

    def test_discovers_one_document_per_manuscript_folder
      assert_equal %W[#{URN}:bnf-fr-818 #{URN}:kb-a-110 #{URN}:ria-23-e-25],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_mets_readme_and_archive_debris_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [4, 0], [skips.skipped_by_rule, skips.unrecognized]
      notes = skips.notes.join("\n")
      assert_match(/README\.md: the deposit's README/, notes)
      assert_match(%r{bnf_ms_fr_818_alto_202509050824/METS\.xml: the manuscript's METS}, notes)
      assert_match(%r{__MACOSX/.*/\._Page5\.xml: macOS archive debris}, notes)
    end

    def test_images_are_skipped_by_rule_and_unknown_files_are_unrecognized
      Dir.mktmpdir do |work|
        FileUtils.cp_r(File.join(FIXTURES, "."), work)
        File.write(File.join(work, DATA, "kb_ms_se_a110_alto_202509050821", "st_bar_2.jpg"), "jpg")
        File.write(File.join(work, DATA, ".DS_Store"), "x")
        FileUtils.mkdir_p(File.join(work, DATA, "bnf_ms_fr_25516_alto_1"))
        File.write(File.join(work, DATA, "bnf_ms_fr_25516_alto_1", "f1.xml"), "<alto/>")
        File.write(File.join(work, DATA, "kb_ms_se_a110_alto_202509050821", "notes.txt"), "x")
        skips = conformance_adapter.discovery_skips(work)
        assert_equal [6, 2], [skips.skipped_by_rule, skips.unrecognized]
        notes = skips.notes.join("\n")
        assert_match(/st_bar_2\.jpg: page image/, notes)
        assert_match(%r{data/\.DS_Store: macOS archive debris}, notes)
        assert_match(%r{bnf_ms_fr_25516_alto_1/f1\.xml: not a page of a known manuscript folder}, notes)
        assert_match(/notes\.txt: not an ALTO page/, notes)
      end
    end

    def test_lines_become_passages_graphemic_and_verbatim
      d = doc("bnf-fr-818")
      assert_equal "fro", d.language
      first = passage("bnf-fr-818", "btv1b10507337z-f29.l1")
      assert_equal "E salueͣ sa uirginite", first.text
      assert_equal({ "page" => "btv1b10507337z_f29", "line_id" => "eSc_line_bbb767c6",
                     "block_id" => "eSc_textblock_94338e45", "block_type" => "MainZone",
                     "line_type" => "default" }, first.annotations)
      assert_equal 73, d.size
      assert_equal "U irge concut ⁊ empreigna", passage("bnf-fr-818", "btv1b10507337z-f29.l2").text
      assert_equal (0...d.size).to_a, d.map(&:sequence)
    end

    def test_the_old_swedish_small_antiphon_rides_verbatim
      d = doc("kb-a-110")
      assert_equal "sv", d.language, "stored sv; config/lect_overrides.yml resolves it to sv:old"
      assert_equal "hafdhe sighnat hona ma̶ rdhr. Ok gik i torneno", passage("kb-a-110", "st-bar-2.l1").text
      assert_equal 27, d.size
    end

    def test_pages_follow_the_mets_order_then_natural_order
      Dir.mktmpdir do |work|
        FileUtils.cp_r(File.join(FIXTURES, "."), work)
        folder = File.join(work, DATA, "bnf_ms_fr_818_alto_202509050824")
        page = File.read(File.join(folder, "btv1b10507337z_f29.xml"))
        File.write(File.join(folder, "btv1b10507337z_f30.xml"), page)
        File.write(File.join(folder, "btv1b10507337z_f4.xml"), page)
        adapter = ADAPTER.new
        ref = adapter.discover(work).find { |r| r.id.end_with?("bnf-fr-818") }
        pages = adapter.parse(ref).map { |p| p.annotations["page"] }.uniq
        assert_equal %w[btv1b10507337z_f29 btv1b10507337z_f30 btv1b10507337z_f4], pages,
                     "f29, f30 in the METS's order; f4, unlisted, after them"
      end
    end

    def test_an_empty_line_mints_nothing_and_keeps_its_number
      citations = doc("ria-23-e-25").map { |p| p.urn.split(":").last }
      refute_includes citations, "page5.l1"
      assert_equal "page5.l2", citations.first
      assert_equal 101, citations.size, "107 TextLines, 6 empty"
    end

    def test_manuscript_axes_ride_metadata
      kb = doc("kb-a-110")
      assert_equal({ "not_before" => 1385, "not_after" => 1400, "raw" => "1385-1400" }, kb.metadata["date"])
      assert_equal "Stockholm, KB, A 110, ff. [250r]–[254r]", kb.metadata["shelfmark"]
      assert_equal "Stockholm", kb.metadata["holding_place"]
      assert_equal "Legend om S. Barbara", kb.metadata["works"]
      assert_equal "Codex Oxenstiernianus (Järtteckensboken)", kb.metadata["codex"]
      assert_equal "Pontus Henningsson", kb.metadata["transcriber"]
      assert_equal "Cursiva gothica recentior", kb.metadata["script"]
      assert_equal "10.5281/zenodo.17062963", kb.metadata["doi"]
      assert_match(/keyed by hand, graphemic/, kb.metadata["transcription"])
      refute kb.metadata.key?("orig_place"), "no origin is stated; the holding is not one"
      refute kb.metadata.key?("text_nature")
    end

    # The README counts 19 transcribed lines for the Irish page; the page
    # carries 107 TextLines that read as an uncorrected recognition — the
    # document says so, and --exclude-ocr drops it.
    def test_the_irish_page_is_declared_a_machine_reading
      ria = doc("ria-23-e-25")
      assert_equal "mga", ria.language
      assert_equal "machine-htr", ria.metadata["text_nature"]
      assert_match(/19 transcribed lines/, ria.metadata["text_note"])
      assert_equal "Lebor na hUidre", ria.metadata["codex"]
    end

    def test_every_zip_folder_has_a_manuscript_row
      assert_equal 7, ADAPTER::MANUSCRIPTS.size
      assert_equal ADAPTER::MANUSCRIPTS.map(&:key).uniq.size, ADAPTER::MANUSCRIPTS.size
      languages = ADAPTER::MANUSCRIPTS.map(&:language).tally
      assert_equal({ "osp" => 2, "frm" => 1, "fro" => 1, "sv" => 1, "de" => 1, "mga" => 1 }, languages)
    end

    def test_the_lect_rows_restore_the_stages_the_stored_codes_drop
      overrides = YAML.safe_load_file(File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"))
      rows = overrides.dig("sources", "transcriboquest-2025")
      assert_equal "sv:old", rows.dig("sv", "lect")
      assert_equal "de:early/bair", rows.dig("de", "lect"), "the Munich Bavarian manuscript"
    end

    def test_keep_takes_the_transcriptions_and_the_readme_only
      root = "TranscriboQuest25_MedVernacReligio"
      assert ADAPTER.keep?("#{root}/data/bne_ms_12732_alto_202509050823/Ayala_Décadas_BNE_fo_18.xml")
      assert ADAPTER.keep?("#{root}/data/bne_ms_12732_alto_202509050823/METS.xml")
      assert ADAPTER.keep?("#{root}/README.md")
      refute ADAPTER.keep?("#{root}/data/bne_ms_12732_alto_202509050823/Ayala_Décadas_BNE_fo_18.jpg")
      refute ADAPTER.keep?("#{root}/README.pdf")
      refute ADAPTER.keep?("__MACOSX/#{root}/data/ria_ms_23_e_25_alto_202509050823/._Page5.xml")
    end

    def test_fetch_reads_the_zip_by_range_with_the_house_agent_and_the_directory_pin
      calls = []
      fake = Struct.new(:result, :doomed_paths) do
        def prepare! = nil
        def not_modified? = false
        def complete! = nil
      end
      adapter = ADAPTER.new(range_fetch: lambda do |**kwargs|
        calls << kwargs
        fake.new(Nabu::ZipRangeFetch::Result.new(sha: ADAPTER::DIRECTORY_SHA256, size: 1, kept: 26, skipped: 84,
                                                 atticked: [], not_modified: false), [])
      end)
      Dir.mktmpdir do |work|
        report = adapter.fetch(work)
        assert_match(/26 members kept by Range, 84 never read/, report.notes)
      end
      assert_equal([ADAPTER::ZIP_URL], calls.map { |c| c[:url] })
      assert_equal Nabu::WikiFetch::USER_AGENT, calls.first[:http].headers["User-Agent"]
      assert_equal ADAPTER::ZENODO_PACE_SECONDS, calls.first[:pace_seconds], "Zenodo reads are spaced"
      assert_operator calls.first[:pace_seconds], :>=, 10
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
        error = assert_raises(Nabu::FetchError) { adapter.fetch(work) }
        assert_match(/the deposit changed/, error.message)
      end
    end
  end
end
