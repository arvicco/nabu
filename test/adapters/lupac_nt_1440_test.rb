# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # The New Testament of Martin Lupáč (1440; ÖNB Cod. 3304), Zenodo
  # 10619017: ten zips of PAGE XML pages, one per transcriber's run of
  # folios. The fixture holds three whole pages in their zips' directories
  # — the opening of Matthew (1r), the first page of 1 Timothy (182v, with
  # typed running-head regions and the manuscript's own foliation), the end
  # of Mark and the preface to Luke (53v, a book boundary) — and one
  # rejected specimen, the cover stub p001.xml of the Mark/Luke zip.
  class LupacNt1440Test < Minitest::Test
    include AdapterConformance

    FIXTURES = File.join(Nabu::TestSupport.fixtures("lupac-nt-1440"), "deposit")
    URN = "urn:nabu:lupac-nt-1440"
    ADAPTER = Nabu::Adapters::LupacNt1440

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "lupac-nt-1440"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_one_document_per_run_of_folios
      assert_equal %W[#{URN}:182v-187r #{URN}:1r-5v #{URN}:51v-56r], conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal 10, ADAPTER::MANUSCRIPTS.size
      assert_equal %w[1r-5v 51v-56r 66v-71r 118r-122v 90r-94v 34r-38v 182v-187r 159v-164r 230v-235r 265v-270r],
                   ADAPTER::MANUSCRIPTS.map(&:key)
    end

    def test_folios_follow_the_page_numbers_from_the_runs_first_folio
      assert_equal "1r", ADAPTER.folio_after("1r", 0)
      assert_equal "53v", ADAPTER.folio_after("51v", 4)
      assert_equal "270r", ADAPTER.folio_after("265v", 9)
    end

    def test_the_opening_of_matthew_is_cited_by_folio_and_line
      d = doc("1r-5v")
      assert_equal 78, d.size, "79 TextLines, one empty"
      lines = d.to_a
      assert_equal "#{URN}:1r-5v:1r.r1.l1", lines.first.urn
      assert_equal "Matuṡ Ewangeta", lines.first.text
      # Mt 1,1 "Kniha vrozenie Jezu Krista syna Davidova syna Abrahamova" —
      # the K is the painted initial, not keyed.
      assert_equal ["niha", "vroze¬", "neho"], lines[1, 3].map(&:text)
      assert_equal "#{URN}:1r-5v:1r.r1.l2", lines[1].urn
      assert_equal "Abraham zplodil Izaaka", lines.find { |p| p.text.start_with?("Abraham zplodil") }.text
      assert_equal [{ "offset" => 6, "length" => 8, "form" => "Ewangeta", "expansion" => "Evangelista" }],
                   lines.first.annotations["abbreviations"]
      assert_equal "1r", lines.first.annotations["page"]
    end

    def test_documents_carry_the_manuscripts_date_place_and_redactor
      d = doc("1r-5v")
      assert_equal "cs", d.language
      assert_equal({ "not_before" => 1440, "not_after" => 1440, "raw" => "1440" }, d.metadata["date"])
      assert_equal "Bohemia", d.metadata["orig_place"]
      assert_equal "Vienna", d.metadata["holding_place"]
      refute d.metadata.key?("place"), "Vienna holds the codex; it is no place claim"
      assert_equal "Vienna, Österreichische Nationalbibliothek, Cod. 3304", d.metadata["shelfmark"]
      assert_match(/Martin Lupáč/, d.metadata["redactor"])
      assert_equal "Julie Mizerová", d.metadata["transcriber"]
      assert_equal "Mt 1,1 - Mt 6,16", d.metadata["passage_range"]
      assert_equal "10.5281/zenodo.10619017", d.metadata["doi"]
      assert_equal "New Testament of Martin Lupáč (1440), ff. 1r–5v: Mt 1,1 - Mt 6,16", d.title
    end

    def test_running_heads_and_foliation_keep_their_own_regions
      d = doc("182v-187r")
      assert_equal 79, d.size
      head = d.to_a.first(2)
      assert_equal ["Prwa", "K∙ Tymoteowi"], head.map(&:text)
      assert_equal(%w[heading heading], head.map { |p| p.annotations["block_type"] })
      foliation = d.to_a.last
      assert_equal "#{URN}:182v-187r:182v.r4.l1", foliation.urn
      assert_equal "182v", foliation.text, "the manuscript's own foliation confirms the folio label"
      refute foliation.annotations.key?("block_type")
      assert_equal "paragraph", d.to_a[2].annotations["block_type"]
    end

    def test_the_book_boundary_page_holds_the_end_of_mark_and_the_preface_to_luke
      d = doc("51v-56r")
      assert_equal 78, d.size
      texts = d.map(&:text)
      assert_includes texts, "Przedmluwa S Iero¬"
      assert_includes texts, "teho Lukaſſe"
      assert(d.all? { |p| p.urn.start_with?("#{URN}:51v-56r:53v.") })
      assert_equal %w[Mark Luke], d.metadata["works"].split("; ")
    end

    def test_the_cover_stub_is_skipped_by_rule_and_strays_are_unrecognized
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(%r{2_Leon_Glaser_51v-56r_Mk_L_pdf/p001\.xml: an empty page stub}, skips.notes.join("\n"))
      Dir.mktmpdir do |work|
        FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*_pdf")), work)
        FileUtils.cp(File.join(work, "1_Julie_Mizerova_1r-5v_Mt_pdf", "p002.xml"),
                     File.join(work, "1_Julie_Mizerova_1r-5v_Mt_pdf", "p012.xml"))
        File.write(File.join(work, "1_Julie_Mizerova_1r-5v_Mt_pdf", "notes.txt"), "x")
        FileUtils.mkdir_p(File.join(work, "11_Someone_1r_pdf"))
        skips = ADAPTER.new.discovery_skips(work)
        assert_equal [1, 3], [skips.skipped_by_rule, skips.unrecognized]
        notes = skips.notes.join("\n")
        assert_match(/p012\.xml: a page outside the record's folio range 1r-5v/, notes)
        assert_match(/notes\.txt: not a PAGE page/, notes)
        assert_match(/11_Someone_1r_pdf: not a zip of the record/, notes)
      end
    end

    FakeFetch = Struct.new(:sha, :calls, :doomed_paths, :atticked) do
      def prepare! = calls << :prepare
      def complete! = calls << :complete
      def cleanup! = calls << :cleanup
      def not_modified? = false
    end

    def test_fetch_reads_the_ten_zips_paced_and_checks_each_pin
      seen = []
      sleeps = []
      adapter = ADAPTER.new(
        zip_fetch: lambda { |**kwargs|
          seen << kwargs
          section = ADAPTER::SECTIONS.find { |s| s.url == kwargs[:url] }
          FakeFetch.new(section.sha256, [], [], [])
        },
        sleeper: ->(seconds) { sleeps << seconds }
      )
      Dir.mktmpdir do |work|
        report = adapter.fetch(work)
        assert_match(/10 of 10 zips unpacked/, report.notes)
      end
      assert_equal 10, seen.size
      assert_equal [10] * 9, sleeps
      assert_equal "https://zenodo.org/api/records/10619017/files/1_Julie_Mizerova_1r-5v_Mt_pdf.zip/content",
                   seen.first[:url]
      assert seen.first[:dir].end_with?("/1_Julie_Mizerova_1r-5v_Mt_pdf")
    end

    def test_a_changed_deposit_fails_before_the_tree_is_touched
      fake = FakeFetch.new("0" * 64, [], [], [])
      adapter = ADAPTER.new(zip_fetch: ->(**) { fake }, sleeper: ->(_) {})
      error = Dir.mktmpdir { |work| assert_raises(Nabu::FetchError) { adapter.fetch(work) } }
      assert_match(/the deposit changed/, error.message)
      assert_equal %i[prepare cleanup], fake.calls
    end
  end
end
