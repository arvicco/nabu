# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # cremma-medieval — CREMMA Medieval (github.com/HTR-United/cremma-medieval):
  # hand-keyed ALTO pages of fourteen Old and Middle French manuscripts.
  # Document = manuscript, passage = line cited <page>.l<n>. Fixture: four
  # real pages verbatim from the tree (two of BnF fr. 1728, one of KBR 9232,
  # one of Penn Codex 909 with an empty line) + one .chocomufin.xml, the
  # rejected derived grain.
  class CremmaMedievalTest < Minitest::Test
    include AdapterConformance

    FIXTURES = Nabu::TestSupport.fixtures("cremma-medieval")
    URN = "urn:nabu:cremma-medieval"
    ADAPTER = Nabu::Adapters::CremmaMedieval

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "cremma-medieval"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def passage(key, citation) = doc(key).find { |p| p.urn == "#{URN}:#{key}:#{citation}" } || flunk(citation)

    def test_discovers_one_document_per_manuscript_folder
      assert_equal %W[#{URN}:bnf-fr-1728 #{URN}:kbr-9232-examensmoraux #{URN}:pennsylvania-codex-909-eneide],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_the_derived_character_table_copy_is_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(/0471\.chocomufin\.xml: the CI's character-table rewrite/, skips.notes.join("\n"))
    end

    def test_images_are_skipped_by_rule_and_unknown_folders_are_unrecognized
      Dir.mktmpdir do |work|
        FileUtils.cp_r(File.join(FIXTURES, "data"), work)
        File.write(File.join(work, "data", "bnf_fr_1728", "btv1b84473026_f5.jpg"), "jpg")
        FileUtils.mkdir_p(File.join(work, "data", "bnf_fr_25516-beuve"))
        File.write(File.join(work, "data", "bnf_fr_25516-beuve", "1r.xml"), "<alto/>")
        File.write(File.join(work, "data", "bnf_fr_1728", "notes.txt"), "x")
        skips = conformance_adapter.discovery_skips(work)
        assert_equal [2, 2], [skips.skipped_by_rule, skips.unrecognized]
        notes = skips.notes.join("\n")
        assert_match(/btv1b84473026_f5\.jpg: page image/, notes)
        assert_match(%r{bnf_fr_25516-beuve/1r\.xml: not a page of a known manuscript folder}, notes)
        assert_match(/notes\.txt: not an ALTO page/, notes)
      end
    end

    def test_lines_become_passages_in_natural_page_order_abbreviations_verbatim
      d = doc("bnf-fr-1728")
      assert_equal "fro", d.language
      first = passage("bnf-fr-1728", "btv1b84473026-f5.l1")
      assert_equal "Ci ꝯm̃ce le liure du gouu̾nem̃t des roys et des pͥces. Le ꝓlogue", first.text
      assert_equal({ "page" => "btv1b84473026_f5", "line_id" => "eSc_line_09b39885",
                     "block_id" => "eSc_textblock_4d75307d", "block_type" => "MainZone",
                     "line_type" => "HeadingLine" }, first.annotations)
      pages = d.map { |p| p.annotations["page"] }.uniq
      assert_equal %w[btv1b84473026_f5 btv1b84473026_f10], pages, "f5 before f10: natural, not lexical, order"
      assert_equal "#{URN}:bnf-fr-1728:btv1b84473026-f10.l65", d.to_a.last.urn
      assert_equal (0...d.size).to_a, d.map(&:sequence)
    end

    def test_an_empty_line_mints_nothing_and_keeps_its_number
      d = doc("pennsylvania-codex-909-eneide")
      citations = d.map { |p| p.urn.split(":").last }
      refute_includes citations, "65v.l23"
      assert_includes citations, "65v.l24"
      assert_equal 81, d.size
      assert_equal "Et toy enee prans uoye a ceste foys", passage("pennsylvania-codex-909-eneide", "65v.l1").text
    end

    def test_manuscript_axes_ride_metadata
      eneide = doc("pennsylvania-codex-909-eneide")
      assert_equal "frm", eneide.language, "15th century: Middle French"
      assert_equal({ "not_before" => 1401, "not_after" => 1500, "raw" => "15th" }, eneide.metadata["date"])
      assert_equal "Philadelphia, University of Pennsylvania, Codex 909", eneide.metadata["shelfmark"]
      assert_equal "Philadelphia", eneide.metadata["holding_place"]
      assert_equal "Énéide", eneide.metadata["works"]
      assert_equal "Lucien Dugaz", eneide.metadata["transcriber"]
      assert_equal 1, eneide.metadata["pages"]
      assert_match(/keyed by hand, graphemic/, eneide.metadata["transcription"])
      refute eneide.metadata.key?("orig_place"), "no origin is stated; the holding is not one"
      kbr = doc("kbr-9232-examensmoraux")
      assert_equal ["frm", "Examens moraux"], [kbr.language, kbr.metadata["works"]]
      assert_equal "aint anselme raconte", kbr.first.text
    end

    def test_every_tree_folder_has_a_manuscript_row
      assert_equal 14, ADAPTER::MANUSCRIPTS.size
      assert_equal ADAPTER::MANUSCRIPTS.map(&:key).uniq.size, ADAPTER::MANUSCRIPTS.size
      dates = ADAPTER::MANUSCRIPTS.group_by(&:language).transform_values(&:size)
      assert_equal({ "fro" => 12, "frm" => 2 }, dates)
    end

    def test_the_copying_date_stages_french_at_the_registry_seam
      assert_equal "fro", ADAPTER.language_for("not_before" => 1301, "not_after" => 1400),
                   "the 14th century straddles the 1330 seam: the ancestor fro"
      assert_equal "frm", ADAPTER.language_for("not_before" => 1330, "not_after" => 1400)
      assert_equal "frm", ADAPTER.language_for("not_before" => 1401, "not_after" => 1500)
      assert_equal "fro", ADAPTER.language_for("not_before" => 1201, "not_after" => 1300)
    end

    def test_fetch_is_a_sparse_clone_of_the_transcribed_pages_only
      calls = []
      adapter = ADAPTER.new
      adapter.define_singleton_method(:git_fetch!) { |**kwargs| calls << kwargs }
      adapter.fetch("/tmp/x")
      assert_equal(["https://github.com/HTR-United/cremma-medieval"], calls.map { |c| c[:repo_url] })
      assert_equal ["/data/*/*.xml", "!/data/*/*.chocomufin.xml"], calls.first[:sparse]
    end
  end
end
