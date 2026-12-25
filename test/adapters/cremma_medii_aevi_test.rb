# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # CREMMA Medii Aevi (github.com/HTR-United/CREMMA-Medieval-LAT): hand-keyed
  # ALTO pages of 21 Latin manuscripts, the manuscript table read from the
  # repository's data-registry.csv. The fixture holds the registry whole,
  # one page of Egerton 821 (12th c., Southern France) with its
  # .chocomufin.xml (the rejected derived grain), and two pages of Laur.
  # Plut. 53.09 — one transcribed, one layout-only (the rejected
  # segmentation grain).
  class CremmaMediiAeviTest < Minitest::Test
    include AdapterConformance

    FIXTURES = File.join(Nabu::TestSupport.fixtures("cremma-medii-aevi"), "repo")
    URN = "urn:nabu:cremma-medii-aevi"
    ADAPTER = Nabu::Adapters::CremmaMediiAevi

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "cremma-medii-aevi"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_one_document_per_registry_folder_with_pages
      assert_equal %W[#{URN}:egerton821 #{URN}:laurentianuspluteus53-09],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal 21, conformance_adapter.manuscripts(FIXTURES).size
      assert_equal ["lat"], conformance_adapter.manuscripts(FIXTURES).map(&:language).uniq
    end

    def test_the_registry_dates_and_places_each_manuscript
      d = doc("egerton821")
      assert_equal "London. BL, Egerton MS 821", d.metadata["shelfmark"]
      assert_equal({ "not_before" => 1100, "not_after" => 1199, "raw" => "1100–1199" }, d.metadata["date"])
      assert_equal "Southern France", d.metadata["orig_place"]
      assert_equal "Medic.", d.metadata["genre"]
      assert_equal "Praegothica", d.metadata["script"]
      assert_match(/Sortes sanctorum/, d.metadata["works"])
      assert_equal "lat", d.language
    end

    def test_an_origin_the_registry_did_not_find_claims_nothing
      d = doc("laurentianuspluteus53-09")
      refute d.metadata.key?("orig_place"), "Origin \"Not found\" mints no place"
      assert_equal({ "not_before" => 1400, "not_after" => 1499, "raw" => "1400–1499" }, d.metadata["date"])
    end

    def test_lines_become_passages
      d = doc("egerton821")
      assert_equal "#{URN}:egerton821:54v.l1", d.first.urn
      assert_equal %w[54v], d.map { |p| p.annotations["page"] }.uniq
    end

    def test_a_layout_only_page_and_the_derived_copy_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [2, 0], [skips.skipped_by_rule, skips.unrecognized]
      notes = skips.notes.join("\n")
      assert_match(%r{LaurentianusPluteus53\.09/Plut\._53\.09_0397\.xml: layout only}, notes)
      assert_match(%r{Egerton821/54v\.chocomufin\.xml: the CI's character-table rewrite}, notes)
      Dir.mktmpdir do |work|
        FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), work)
        File.write(File.join(work, "data", "Egerton821", "54v.txt"), "text")
        File.write(File.join(work, "data", "Egerton821", "54v.jpg"), "jpg")
        FileUtils.mkdir_p(File.join(work, "data", "Unknown1"))
        File.write(File.join(work, "data", "Unknown1", "1r.xml"), "<alto/>")
        notes = ADAPTER.new.discovery_skips(work).notes.join("\n")
        assert_match(%r{Egerton821/54v\.txt: a derived plain-text copy}, notes)
        assert_match(%r{Egerton821/54v\.jpg: page image}, notes)
        assert_match(%r{Unknown1/1r\.xml: not a page of a folder the data registry names}, notes)
      end
    end

    def test_page_labels_with_spaces_fold_to_a_citation
      assert_equal "biblioteca-apostolica-vaticana-ms-cod-pal-lat-373-2r",
                   ADAPTER.page_key("Biblioteca Apostolica Vaticana, ms. Cod. pal. lat. 373 - 2r")
    end

    def test_fetch_is_a_sparse_clone_of_the_registry_and_the_transcribed_pages
      calls = []
      adapter = ADAPTER.new
      adapter.define_singleton_method(:git_fetch!) { |**kwargs| calls << kwargs }
      adapter.fetch("/tmp/x")
      assert_equal(["https://github.com/HTR-United/CREMMA-Medieval-LAT"], calls.map { |c| c[:repo_url] })
      assert_equal ["/data-registry.csv", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"], calls.first[:sparse]
    end
  end
end
