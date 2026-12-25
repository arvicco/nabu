# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # The four HTRomance sets (github.com/HTRomance-Project): hand-keyed ALTO
  # pages of BnF manuscripts, one class for the shared layout, one thin
  # subclass per repository. Each fixture holds the repository's README.md
  # whole (the manuscript table the adapter reads) and a few real pages
  # verbatim, plus one .chocomufin.xml — the rejected derived grain — and,
  # for Latin, one layout-only page (the rejected segmentation grain).
  module HtromanceFixtures
    def self.dir(slug) = File.join(Nabu::TestSupport.fixtures(slug), "repo")
  end

  class HtromanceFrenchTest < Minitest::Test
    include AdapterConformance

    FIXTURES = HtromanceFixtures.dir("htromance-french")
    URN = "urn:nabu:htromance-french"
    ADAPTER = Nabu::Adapters::HtromanceFrench

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "htromance-french"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_discovers_one_document_per_manuscript_folder_with_pages
      assert_equal %W[#{URN}:bnf-arsenal-ms-3350 #{URN}:bnf-arsenal-ms-3525],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_the_readme_table_gives_every_folder_its_manuscript
      manuscripts = conformance_adapter.manuscripts(FIXTURES)
      assert_equal 33, manuscripts.size, "35 rows, two folders named twice (fr. 13568, fr. 1881)"
      froissart = manuscripts.find { |m| m.key == "bnf-fr-13568" }
      assert_equal ["Mémoires de saint Louis", "Mémoires de Froissart"], froissart.works
      assert_equal({ "fro" => 27, "frm" => 6 }, manuscripts.group_by(&:language).transform_values(&:size))
    end

    def test_lines_become_passages_with_the_manuscript_axes
      d = doc("bnf-arsenal-ms-3525")
      assert_equal "fro", d.language
      assert_equal "Adis souloient les merueilles", d.first.text
      assert_equal "#{URN}:bnf-arsenal-ms-3525:btv1b550008195-f180.l1", d.first.urn
      assert_equal %w[btv1b550008195_f180 btv1b550008195_f182], d.map { |p| p.annotations["page"] }.uniq
      assert_equal 44, d.size
      assert_equal({ "not_before" => 1301, "not_after" => 1400, "raw" => "14th" }, d.metadata["date"])
      assert_equal "Paris, BnF, Arsenal, ms. 3525", d.metadata["shelfmark"]
      assert_equal "Dit des trois Dames de Paris", d.metadata["works"]
      assert_equal ["88v-91v", "vers", "https://gallica.bnf.fr/ark:/12148/btv1b550008195"],
                   d.metadata.values_at("folios", "form", "gallica")
      refute d.metadata.key?("orig_place"), "no origin is stated; the holding is not one"
    end

    def test_a_fifteenth_century_copy_is_middle_french_and_an_unnamed_work_mints_no_works
      d = doc("bnf-arsenal-ms-3350")
      assert_equal "frm", d.language
      assert_equal "Narratives", d.metadata["genre"]
      refute d.metadata.key?("works"), "Content \"_\" names no work"
      assert_equal "Paris, BnF, Arsenal, ms. 3350", d.title
      assert_equal "E Iours du sainct uendredi", d.first.text
    end

    def test_empty_lines_mint_nothing
      d = doc("bnf-arsenal-ms-3350")
      assert_equal 14, d.size
      assert_equal (0...d.size).to_a, d.map(&:sequence)
    end

    def test_derived_copies_and_images_are_skipped_by_rule_unknown_folders_unrecognized
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      Dir.mktmpdir do |work|
        FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), work)
        File.write(File.join(work, "data", "bnf-arsenal-ms-3525", "btv1b550008195_f180.jpg"), "jpg")
        FileUtils.mkdir_p(File.join(work, "data", "bnf-fr-99999"))
        File.write(File.join(work, "data", "bnf-fr-99999", "f1.xml"), "<alto/>")
        File.write(File.join(work, "data", "bnf-arsenal-ms-3525", "notes.txt"), "x")
        notes = ADAPTER.new.discovery_skips(work).notes.join("\n")
        assert_match(/btv1b550008195_f180\.jpg: page image/, notes)
        assert_match(%r{bnf-fr-99999/f1\.xml: not a page of a folder the README's table names}, notes)
        assert_match(/notes\.txt: not an ALTO page/, notes)
      end
    end

    def test_fetch_is_a_sparse_clone_of_the_readme_and_the_transcribed_pages
      calls = []
      adapter = ADAPTER.new
      adapter.define_singleton_method(:git_fetch!) { |**kwargs| calls << kwargs }
      adapter.fetch("/tmp/x")
      assert_equal(["https://github.com/HTRomance-Project/medieval-french"], calls.map { |c| c[:repo_url] })
      assert_equal ["/README.md", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"], calls.first[:sparse]
    end
  end

  class HtromanceLatinTest < Minitest::Test
    include AdapterConformance

    FIXTURES = HtromanceFixtures.dir("htromance-latin")
    URN = "urn:nabu:htromance-latin"
    ADAPTER = Nabu::Adapters::HtromanceLatin

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "htromance-latin"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def test_a_folder_with_a_diacritic_folds_to_an_ascii_key
      assert_equal %W[#{URN}:bnf-lat-13388 #{URN}:bnf-smith-lesouef-12],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      smith = documents.last
      assert_equal "bnf-smith-lesouëf-12", smith.metadata["upstream_folder"]
      assert_equal "Paris, BnF, Smith-Lesouëf 12", smith.metadata["shelfmark"]
      assert_equal "celerare maturabo serenissime Caesar: Aug:", smith.to_a.last.text
    end

    def test_every_manuscript_is_bare_latin_dated_by_its_own_century
      manuscripts = conformance_adapter.manuscripts(FIXTURES)
      assert_equal 27, manuscripts.size
      assert_equal ["lat"], manuscripts.map(&:language).uniq
      carolingian = documents.first
      assert_equal({ "not_before" => 801, "not_after" => 900, "raw" => "9th" }, carolingian.metadata["date"])
      assert_equal "ducas me in uita aeternam. Amen.", carolingian.first.text
      assert_equal 28, carolingian.size
    end

    def test_a_layout_only_page_is_skipped_by_rule_beside_the_derived_copy
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [2, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_match(%r{bnf-lat-6337/btv1b8452769g_f9\.xml: layout only}, skips.notes.join("\n"))
    end

    def test_a_line_that_folds_to_nothing_keeps_its_raw_text_as_search_form
      Dir.mktmpdir do |work|
        FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), work)
        page = File.join(work, "data", "bnf-lat-13388", "btv1b105423611-f21.xml")
        xml = File.read(page).sub('CONTENT="DIC"', "CONTENT=\"̾\"")
        File.write(page, xml)
        adapter = ADAPTER.new
        ref = adapter.discover(work).first
        mark = adapter.parse(ref).find { |p| p.text == "̾" } || flunk("the lone mark line is missing")
        assert_equal "̾", mark.text_normalized
      end
    end
  end

  class HtromanceSpainTest < Minitest::Test
    include AdapterConformance

    FIXTURES = HtromanceFixtures.dir("htromance-spain")
    URN = "urn:nabu:htromance-spain"
    ADAPTER = Nabu::Adapters::HtromanceSpain

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "htromance-spain"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def test_each_manuscript_carries_its_own_language
      assert_equal({ "#{URN}:bnf-esp-229" => "osp", "#{URN}:bnf-esp-368" => "es" },
                   documents.to_h { |d| [d.urn, d.language] })
      assert_equal "Concluye contͣ la fortuna", documents.first.first.text
      assert_equal "#{URN}:bnf-esp-368:dialogos-grado-perfecion-v5.l1", documents.last.first.urn
    end

    def test_the_language_table_covers_exactly_the_readme_folders
      folders = conformance_adapter.manuscripts(FIXTURES).map { |m| m.extra.fetch("upstream_folder") }
      assert_equal folders.sort, ADAPTER::LANGUAGES.keys.sort
      assert_equal({ "osp" => 8, "es" => 1, "ca" => 5, "an" => 1 }, ADAPTER::LANGUAGES.values.tally)
    end
  end

  class HtromanceItalianTest < Minitest::Test
    include AdapterConformance

    FIXTURES = HtromanceFixtures.dir("htromance-italian")
    URN = "urn:nabu:htromance-italian"
    ADAPTER = Nabu::Adapters::HtromanceItalian

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "htromance-italian"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def test_venetian_manuscripts_ride_vec_the_rest_it
      assert_equal({ "#{URN}:bnf-it-1534" => "it", "#{URN}:bnf-it-912" => "vec" },
                   documents.to_h { |d| [d.urn, d.language] })
      prices = documents.last
      assert_equal "Vſanſe di tome", prices.to_a[1].text
      assert_equal({ "not_before" => 1301, "not_after" => 1400, "raw" => "14th" }, prices.metadata["date"])
    end

    def test_the_language_table_covers_exactly_the_readme_folders
      folders = conformance_adapter.manuscripts(FIXTURES).map { |m| m.extra.fetch("upstream_folder") }
      assert_equal folders.sort, ADAPTER::LANGUAGES.keys.sort
    end
  end
end
