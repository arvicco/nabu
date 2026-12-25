# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # castilian-htr — the late medieval Castilian HTR ground truth (Zenodo
  # 8406222, v2): hand-keyed allographetic ALTO pages of the Regimiento de
  # los príncipes in 11 witnesses and of 20 out-of-domain Castilian books.
  # Document = witness (in-domain) or text (out-of-domain), passage = line
  # cited <page>.l<n>. Fixture: five real ALTO members of the deposit's zip,
  # byte-identical — M p. 12, S Hand_A pg_1, and the out-of-domain bodleian1
  # (Tesoro), bodleian2 (the Seville privilege), calila_1 (Calila X-III-4)
  # — and pg_12.normalized.xml, the rejected graphematic-copy grain.
  class CastilianHtrTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("castilian-htr")
    URN = "urn:nabu:castilian-htr"
    ADAPTER = Nabu::Adapters::CastilianHtr
    IN = File.join("corpus", "in_domain")
    OUT = File.join("corpus", "out_of_domain")

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "castilian-htr"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def passage(key, citation) = doc(key).find { |p| p.urn == "#{URN}:#{key}:#{citation}" } || flunk(citation)

    def test_discovers_one_document_per_witness_and_per_out_of_domain_text
      assert_equal %W[#{URN}:calila-x-iii-4 #{URN}:privilegio-sevilla #{URN}:regimiento-m #{URN}:regimiento-s
                      #{URN}:tesoro], conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_the_graphematic_copy_is_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(/pg_12\.normalized\.xml: the graphematic copy/, skips.notes.join("\n"))
    end

    def test_images_are_skipped_by_rule_and_unknown_files_are_unrecognized
      Dir.mktmpdir do |work|
        FileUtils.cp_r(File.join(FIXTURES, "."), work)
        File.write(File.join(work, IN, "Esc_M", "pg_12.png"), "png")
        page = File.read(File.join(work, OUT, "calila_1.xml"))
        File.write(File.join(work, OUT, "calila_3.xml"), page)
        FileUtils.mkdir_p(File.join(work, IN, "Tol_X"))
        File.write(File.join(work, IN, "Tol_X", "pg_1.xml"), page)
        File.write(File.join(work, "corpus", "train.tsv"), "x")
        skips = conformance_adapter.discovery_skips(work)
        assert_equal [2, 3], [skips.skipped_by_rule, skips.unrecognized]
        notes = skips.notes.join("\n")
        assert_match(/pg_12\.png: page image/, notes)
        assert_match(/calila_3\.xml: not a page of a text in the paper's Table 7/, notes)
        assert_match(%r{Tol_X/pg_1\.xml: not a page of a known witness folder}, notes)
        assert_match(/train\.tsv: not an ALTO page/, notes)
      end
    end

    def test_lines_are_allographetic_and_verbatim
      m = doc("regimiento-m")
      assert_equal "osp", m.language
      first = passage("regimiento-m", "pg-12.l1")
      assert_equal "ꝺellos ¶ etpues que aſy es ꝺeſte ꝺepartimjēto ꝺelos goueɼna", first.text
      assert_equal "MainZone", first.annotations["block_type"]
      assert_equal 32, m.size, "Table 1: M1, 1 page, 32 lines"
    end

    def test_a_hand_sub_folder_rides_the_page_label
      s = doc("regimiento-s")
      line = passage("regimiento-s", "hand-a-pg-1.l1")
      assert_equal "¶El pꝛologo", line.text
      assert_equal "Hand_A/pg_1", line.annotations["page"]
      assert_equal "HeadingLine:rubric", line.annotations["line_type"]
      assert_equal 94, s.size
    end

    def test_hands_that_restart_the_numbering_keep_distinct_citations_in_hand_order
      Dir.mktmpdir do |work|
        FileUtils.cp_r(File.join(FIXTURES, "."), work)
        page = File.read(File.join(work, IN, "Val_S", "Hand_A", "pg_1.xml"))
        FileUtils.mkdir_p(File.join(work, IN, "Val_S", "Hand_D"))
        File.write(File.join(work, IN, "Val_S", "Hand_D", "pg_1.xml"), page)
        adapter = ADAPTER.new
        ref = adapter.discover(work).find { |r| r.id.end_with?("regimiento-s") }
        pages = adapter.parse(ref).map { |p| p.annotations["page"] }.uniq
        assert_equal %w[Hand_A/pg_1 Hand_D/pg_1], pages
      end
    end

    def test_out_of_domain_texts_carry_the_papers_table_seven
      tesoro = doc("tesoro")
      assert_equal 25, tesoro.size, "Table 7: Tesoretto, 25 lines"
      assert_equal({ "not_before" => 1467, "not_after" => 1467, "raw" => "1467" }, tesoro.metadata["date"])
      assert_equal "Brunetto Latini", tesoro.metadata["author"]
      assert_equal "Oxford, Bodleian Library, MS. Span. d. 1", tesoro.metadata["shelfmark"]
      assert_equal 28, doc("privilegio-sevilla").size, "Table 7: Privilegio, 28 lines"
      assert_match(/\ALlla muy noble ⁊ muyleal cibꝺat/, passage("privilegio-sevilla", "bodleian2.l1").text)
      assert_equal 32, doc("calila-x-iii-4").size, "Table 7: Calila1, 32 lines"
    end

    def test_witness_axes_ride_metadata
      m = doc("regimiento-m")
      assert_equal [1401, 1500], [m.metadata.dig("date", "not_before"), m.metadata.dig("date", "not_after")]
      assert_equal "El Escorial, RBME, ms. h.I.8", m.metadata["shelfmark"]
      assert_equal "M", m.metadata["siglum"]
      assert_equal "Regimiento de los príncipes", m.metadata["works"]
      assert_equal "10.46298/jdmdh.10416", m.metadata["paper_doi"]
      refute m.metadata.key?("orig_place"), "no origin is stated; the holding is not one"
      z = ADAPTER::WITNESSES.find { |w| w.key == "regimiento-z" }
      assert_equal [1494, 1494], [z.date["not_before"], z.date["not_after"]]
    end

    def test_the_tables_cover_eleven_witnesses_and_twenty_texts_with_twenty_nine_pages
      assert_equal 11, ADAPTER::WITNESSES.size
      assert_equal 20, ADAPTER::TEXTS.size
      assert_equal 29, ADAPTER::STEMS.size
      assert_equal ADAPTER::MANUSCRIPTS.map(&:key).uniq.size, ADAPTER::MANUSCRIPTS.size
    end

    def test_keep_takes_the_alto_pages_only
      assert ADAPTER.keep?("corpus/in_domain/Val_S/Hand_A/pg_1.xml")
      assert ADAPTER.keep?("corpus/out_of_domain/calila_1.xml")
      refute ADAPTER.keep?("corpus/in_domain/Esc_M/pg_12.normalized.xml")
      refute ADAPTER.keep?("corpus/in_domain/Sev_R/pg_0001_HGa9VWi.pdf_page_1.png")
      refute ADAPTER.keep?("scripts/.idea/misc.xml")
      refute ADAPTER.keep?("corpus/table_ood.csv")
    end

    def test_fetch_reads_paced_coalesced_runs_with_the_directory_pin
      calls = []
      fake = Struct.new(:result, :doomed_paths) do
        def prepare! = nil
        def not_modified? = false
        def complete! = nil
      end
      adapter = ADAPTER.new(range_fetch: lambda do |**kwargs|
        calls << kwargs
        fake.new(Nabu::ZipRangeFetch::Result.new(sha: ADAPTER::DIRECTORY_SHA256, size: 1, kept: 347, skipped: 742,
                                                 atticked: [], not_modified: false), [])
      end)
      Dir.mktmpdir { |work| assert_match(/347 members kept by Range/, adapter.fetch(work).notes) }
      assert_equal([ADAPTER::ZIP_URL], calls.map { |c| c[:url] })
      assert calls.first[:coalesce]
      assert_equal 10, calls.first[:pace_seconds]
    end
  end
end
