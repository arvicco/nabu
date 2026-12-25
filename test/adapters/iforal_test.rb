# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # The iForal charters (github.com/Arch-W/iForal-Dataset): PAGE XML lines
  # of 67 Portuguese royal charters of 1217–1491, one folder per charter
  # named foral_de_<place>[_<n>]_<year>. The fixture holds the README whole
  # and three charters whole: a Latin one (Vila Franca 1217), an Old
  # Portuguese one with an ordinal in its folder name (Telões de Aguiar,
  # the second of 1255) and a Portuguese one after 1400 (Guardão 1472).
  class IforalTest < Minitest::Test
    include AdapterConformance

    FIXTURES = File.join(Nabu::TestSupport.fixtures("iforal"), "repo")
    URN = "urn:nabu:iforal"
    ADAPTER = Nabu::Adapters::Iforal

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "iforal"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_one_document_per_charter_folder
      assert_equal %W[#{URN}:guardao-1472 #{URN}:teloes-de-aguiar-2-1255 #{URN}:vila-franca-1217],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_the_folder_name_gives_the_charter_its_year_and_place
      d = doc("teloes-de-aguiar-2-1255")
      assert_equal({ "not_before" => 1255, "not_after" => 1255, "raw" => "1255" }, d.metadata["date"])
      assert_equal "Telões de Aguiar", d.metadata["place"]
      assert_equal "Portugal", d.metadata["place_country"]
      assert_equal "foral_de_teloes_de_aguiar_2_1255", d.metadata["upstream_folder"]
      assert_equal "Foral de Telões de Aguiar (1255, second charter)", d.title
      refute d.metadata.key?("orig_place"), "the town granted the charter is not where it was written"
    end

    def test_latin_charters_ride_lat_and_portuguese_ones_split_at_the_fifteenth_century
      assert_equal "lat", doc("vila-franca-1217").language
      assert_equal "roa-opt", doc("teloes-de-aguiar-2-1255").language
      assert_equal "pt", doc("guardao-1472").language
    end

    def test_lines_become_passages_cited_by_page_region_and_line
      d = doc("vila-franca-1217")
      assert_equal "#{URN}:vila-franca-1217:1.r1.l1", d.first.urn
      assert_equal "Vila Franca", d.metadata["place"]
      assert_equal 17, d.size
      assert_equal "For d Villa Franca", d.first.text, "the later copy's rubric is kept with the charter"
      assert_equal "n nne s. ⁊ ĩdiuidue tinitatis patis ⁊ f. ⁊ s. sci uniꝰ sũmi", d.to_a[1].text
      assert_equal "text", d.first.annotations["block_type"]
      assert_match(/non-specialist/, d.metadata["transcription"])
    end

    def test_the_language_and_place_tables_cover_every_charter_name_they_claim
      assert_equal 67, ADAPTER::CHARTERS.size
      assert_equal({ "lat" => 50, "pt" => 17 }, ADAPTER::CHARTERS.values.tally)
      places = ADAPTER::CHARTERS.keys.map { |folder| ADAPTER.parse_folder(folder).fetch(:place) }.uniq
      assert_equal places.sort, ADAPTER::PLACES.keys.sort
    end

    def test_images_are_skipped_by_rule_and_unknown_folders_are_unrecognized
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized]
      Dir.mktmpdir do |work|
        FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), work)
        File.write(File.join(work, "data", "foral_de_guardao_1472", "1.jpg"), "jpg")
        FileUtils.mkdir_p(File.join(work, "data", "foral_de_lisboa_1179"))
        File.write(File.join(work, "data", "foral_de_lisboa_1179", "1.xml"), "<PcGts/>")
        File.write(File.join(work, "data", "foral_de_guardao_1472", "notes.txt"), "x")
        skips = ADAPTER.new.discovery_skips(work)
        assert_equal [1, 2], [skips.skipped_by_rule, skips.unrecognized]
        notes = skips.notes.join("\n")
        assert_match(%r{foral_de_guardao_1472/1\.jpg: page image}, notes)
        assert_match(%r{foral_de_lisboa_1179/1\.xml: not a charter the adapter's table names}, notes)
        assert_match(/notes\.txt: not a PAGE page/, notes)
      end
    end

    def test_fetch_is_a_sparse_clone_of_the_transcribed_pages
      calls = []
      adapter = ADAPTER.new
      adapter.define_singleton_method(:git_fetch!) { |**kwargs| calls << kwargs }
      adapter.fetch("/tmp/x")
      assert_equal(["https://github.com/Arch-W/iForal-Dataset"], calls.map { |c| c[:repo_url] })
      assert_equal ["/README.md", "/data/*/*.xml"], calls.first[:sparse]
    end
  end
end
