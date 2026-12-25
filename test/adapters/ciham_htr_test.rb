# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # The two CIHAM-HTR sets (github.com/CIHAM-HTR): hand-keyed ALTO pages
  # of medieval manuscripts, one class for the shared layout, one thin
  # subclass per repository with its manuscript table. Each fixture holds
  # the repository's README.md whole and a few real pages verbatim; the
  # Liber fixture also holds one .chocomufin.xml — the rejected derived
  # grain.
  module CihamHtrFixtures
    def self.dir(slug) = File.join(Nabu::TestSupport.fixtures(slug), "repo")
  end

  class CihamLiberTest < Minitest::Test
    include AdapterConformance

    FIXTURES = CihamHtrFixtures.dir("ciham-liber")
    URN = "urn:nabu:ciham-liber"
    ADAPTER = Nabu::Adapters::CihamLiber

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "ciham-liber"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_discovers_one_document_per_manuscript_folder_with_pages
      assert_equal %W[#{URN}:bnf-fr-263 #{URN}:lisboa-bibl-nac-135], conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_the_table_names_four_volumes_of_three_works
      manuscripts = conformance_adapter.manuscripts(FIXTURES)
      assert_equal %w[bnf-naf-27401 bnf-fr-263 lisboa-bibl-nac-134 lisboa-bibl-nac-135], manuscripts.map(&:key)
      assert_equal({ "fro" => 1, "frm" => 1, "lat" => 2 }, manuscripts.group_by(&:language).transform_values(&:size))
    end

    def test_lines_become_passages_with_the_manuscript_axes
      d = doc("bnf-fr-263")
      assert_equal "frm", d.language
      assert_equal "Sil me plaist a parler en une ꝑtie", d.first.text
      assert_equal "#{URN}:bnf-fr-263:198r.l1", d.first.urn
      assert_equal %w[198r 198v], d.map { |p| p.annotations["page"] }.uniq
      assert_equal 163, d.size
      assert_equal({ "not_before" => 1401, "not_after" => 1500, "raw" => "15th" }, d.metadata["date"])
      assert_equal "Paris, BnF, fr. 263", d.metadata["shelfmark"]
      assert_equal "Pierre Bersuire, French translation of Livy", d.metadata["works"]
      assert_equal "https://gallica.bnf.fr/ark:/12148/btv1b8451118s", d.metadata["gallica"]
      assert_equal "Martina Lenzi", d.metadata["transcriber"]
      refute d.metadata.key?("orig_place"), "no origin is stated; the holding is not one"
    end

    def test_the_lisbon_volume_is_latin_and_its_empty_line_mints_nothing
      d = doc("lisboa-bibl-nac-135")
      assert_equal "lat", d.language
      assert_equal "Lisbon, Biblioteca Nacional de Portugal, IL. 135", d.metadata["shelfmark"]
      assert_equal ["021-Trevet Lisboa 2 483"], d.map { |p| p.annotations["page"] }.uniq
      assert_match(/\A021-trevet-lisboa-2-483\.l\d+\z/, d.first.urn.split(":").last)
      xml = File.read(File.join(FIXTURES, "data", "Lisboa_bibl_nac_135", "021-Trevet Lisboa 2 483.mufichecker.xml"))
      assert_equal xml.scan("<TextLine").size - 1, d.size
      assert_equal (0...d.size).to_a, d.map(&:sequence)
    end

    def test_derived_copies_and_images_are_skipped_by_rule_unknown_folders_unrecognized
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(%r{BnF_fr_263/198r\.mufichecker\.chocomufin\.xml: the CI's character-table rewrite},
                   skips.notes.join("\n"))
      Dir.mktmpdir do |work|
        FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), work)
        File.write(File.join(work, "data", "BnF_fr_263", "198r.jpg"), "jpg")
        FileUtils.mkdir_p(File.join(work, "data", "BnF_fr_999"))
        File.write(File.join(work, "data", "BnF_fr_999", "f1.mufichecker.xml"), "<alto/>")
        File.write(File.join(work, "data", "BnF_fr_263", "notes.txt"), "x")
        notes = ADAPTER.new.discovery_skips(work).notes.join("\n")
        assert_match(/198r\.jpg: page image/, notes)
        assert_match(%r{BnF_fr_999/f1\.mufichecker\.xml: not a folder of the manuscript table}, notes)
        assert_match(/notes\.txt: not an ALTO page/, notes)
      end
    end

    def test_fetch_is_a_sparse_clone_of_the_transcribed_pages
      calls = []
      adapter = ADAPTER.new
      adapter.define_singleton_method(:git_fetch!) { |**kwargs| calls << kwargs }
      adapter.fetch("/tmp/x")
      assert_equal(["https://github.com/CIHAM-HTR/Liber"], calls.map { |c| c[:repo_url] })
      assert_equal ["/README.md", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"], calls.first[:sparse]
    end

    def test_the_manifest_carries_the_licence_and_citation
      manifest = ADAPTER.manifest
      assert_equal "attribution", manifest.license_class
      assert_match(/CC-BY 4\.0/, manifest.license)
      assert_match(/Aruta, D\., Lenzi, M\., Le Huërou, A\., Possamaï, M\., & Pinche, A\. \(2023\)/, manifest.license)
    end
  end

  class CihamFabliauxTest < Minitest::Test
    include AdapterConformance

    FIXTURES = CihamHtrFixtures.dir("ciham-fabliaux")
    URN = "urn:nabu:ciham-fabliaux"
    ADAPTER = Nabu::Adapters::CihamFabliaux

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "ciham-fabliaux"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_five_manuscripts_all_old_french
      manuscripts = conformance_adapter.manuscripts(FIXTURES)
      assert_equal 5, manuscripts.size
      assert_equal ["fro"], manuscripts.map(&:language).uniq
      assert_equal %W[#{URN}:bern-354 #{URN}:bnf-fr-837], conformance_adapter.discover(FIXTURES).map(&:id)
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized]
    end

    def test_bern_is_held_in_bern_and_dated_by_its_century
      d = doc("bern-354")
      assert_equal "Bern, Burgerbibliothek, Cod. 354", d.metadata["shelfmark"]
      assert_equal "Bern", d.metadata["holding_place"]
      assert_equal({ "not_before" => 1301, "not_after" => 1400, "raw" => "14th" }, d.metadata["date"])
      assert_equal "Berangier au long cul", d.metadata["works"]
      assert_equal 60, d.size
      assert_equal "#{URN}:bern-354:e-codices-bbb-0354-146v-max.l1", d.first.urn
    end

    def test_the_paris_manuscript_of_the_trois_dames
      d = doc("bnf-fr-837")
      assert_equal "Paris, BnF, fr. 837 — Trois dames qui troverent un vit", d.title
      assert_equal({ "not_before" => 1201, "not_after" => 1300, "raw" => "13th" }, d.metadata["date"])
      assert_equal 99, d.size
    end
  end
end
