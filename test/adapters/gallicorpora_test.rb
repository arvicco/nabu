# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/adapter_conformance"

module Adapters
  # The two Gallicorpora sets (github.com/Gallicorpora): hand-keyed ALTO
  # pages of Gallica items, one class for the shared layout, one thin
  # subclass per repository. Each fixture holds, per item, its TEI file
  # trimmed to the header (the catalogue facts the adapter reads; the body
  # is a derived copy of the pages) and one real page verbatim; the
  # manuscripts fixture adds one .chocomufin.xml, the rejected derived
  # grain.
  module GallicorporaFixtures
    def self.dir(slug) = File.join(Nabu::TestSupport.fixtures(slug), "repo")
  end

  class GallicorporaManuscriptsTest < Minitest::Test
    include AdapterConformance

    FIXTURES = GallicorporaFixtures.dir("gallicorpora-manuscripts")
    URN = "urn:nabu:gallicorpora-manuscripts"
    ADAPTER = Nabu::Adapters::GallicorporaManuscripts

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "gallicorpora-manuscripts"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_one_document_per_item_with_a_tei_header
      assert_equal %W[#{URN}:btv1b10549431k #{URN}:btv1b84260029],
                   conformance_adapter.discover(FIXTURES).map(&:id)
      assert_empty(Dir.mktmpdir { |empty| conformance_adapter.discover(empty).to_a })
    end

    def test_the_header_gives_shelfmark_date_and_title
      d = doc("btv1b10549431k")
      assert_equal "Bibliothèque nationale de France. Département des Manuscrits. Français 1376",
                   d.metadata["shelfmark"]
      assert_equal({ "not_before" => 1285, "not_after" => 1315, "raw" => "1285-1315" }, d.metadata["date"])
      assert_equal "Aimon de Varennes, Florimont ; Chrétien de Troyes, Erec et Enide", d.title
      assert_equal ["Bibliothèque nationale de France", "Paris"], d.metadata.values_at("repository", "holding_place")
      refute d.metadata.key?("orig_place"), "a manuscript's header names no origin"
    end

    def test_a_copy_before_1330_is_old_french_an_undated_one_rides_the_sets_frm
      assert_equal "fro", doc("btv1b10549431k").language
      undated = doc("btv1b84260029")
      assert_equal "frm", undated.language
      refute undated.metadata.key?("date"), "the catalogue record was not found: undated, never the set's century"
      assert_equal "« La Legende des Sains » [de JACQUES DE VORAGINE], traduction de « JEHAN BELET ».", undated.title
    end

    def test_lines_become_passages
      d = doc("btv1b10549431k")
      assert_equal "#{URN}:btv1b10549431k:btv1b10549431k-f197.l1", d.first.urn
      assert_equal 77, d.size
      assert_equal "https://gallica.bnf.fr/ark:/12148/btv1b10549431k", d.metadata["gallica"]
    end

    def test_a_title_with_an_incipit_keeps_the_title_only
      assert_equal "Chronique fabuleuse des règnes de Philippe-Auguste, de saint Louis et de Philippe le Hardi. " \
                   "(1180-1292.)",
                   ADAPTER.title_for("Chronique fabuleuse des règnes de Philippe-Auguste, de saint Louis et de " \
                                     "Philippe le Hardi. (1180-1292.)Début : « Cy commence aulcunez croniquez »")
    end

    def test_derived_copies_text_and_images_are_skipped_by_rule_unknown_folders_unrecognized
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      Dir.mktmpdir do |work|
        FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")), work)
        data = File.join(work, "data")
        File.write(File.join(data, "btv1b10549431k", "btv1b10549431k_f197.jpg"), "jpg")
        File.write(File.join(data, "btv1b10549431k.txt"), "text")
        FileUtils.mkdir_p(File.join(data, "btv1b99999999"))
        File.write(File.join(data, "btv1b99999999", "btv1b99999999_f1.xml"), "<alto/>")
        notes = ADAPTER.new.discovery_skips(work).notes.join("\n")
        assert_match(/btv1b10549431k_f197\.jpg: page image/, notes)
        assert_match(/btv1b10549431k\.txt: a derived plain-text copy/, notes)
        assert_match(%r{btv1b99999999/btv1b99999999_f1\.xml: no TEI header}, notes)
      end
    end

    def test_fetch_is_a_sparse_clone_of_the_headers_and_the_transcribed_pages
      calls = []
      adapter = ADAPTER.new
      adapter.define_singleton_method(:git_fetch!) { |**kwargs| calls << kwargs }
      adapter.fetch("/tmp/x")
      assert_equal(["https://github.com/Gallicorpora/HTR-MSS-15e-Siecle"], calls.map { |c| c[:repo_url] })
      assert_equal ["/data/*.xml", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"], calls.first[:sparse]
    end
  end

  class GallicorporaIncunabulaTest < Minitest::Test
    include AdapterConformance

    FIXTURES = GallicorporaFixtures.dir("gallicorpora-incunabula")
    URN = "urn:nabu:gallicorpora-incunabula"
    ADAPTER = Nabu::Adapters::GallicorporaIncunabula

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "gallicorpora-incunabula"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    def test_a_print_carries_its_year_printer_and_place_of_printing
      d = doc("bpt6k1521441j")
      assert_equal "frm", d.language
      assert_equal({ "not_before" => 1483, "not_after" => 1483, "raw" => "1483" }, d.metadata["date"])
      assert_equal "Lyon", d.metadata["orig_place"], "the catalogue's supplied-place bracket is dropped"
      assert_equal "[Lyon", d.metadata["imprint_place"]
      assert_equal "imprimeur de l'\"Abusé en court\" (GW 133)", d.metadata["printer"]
      assert_equal "Bibliothèque nationale de France, RES-Y2-364", d.metadata["shelfmark"]
      assert_equal "[Les quatre fils Aymon]", d.title
    end

    def test_an_undated_print_without_an_imprint_claims_neither
      d = doc("btv1b8600164t")
      assert_equal "frm", d.language
      refute d.metadata.key?("date")
      refute d.metadata.key?("orig_place")
      assert_equal "français moyen", d.metadata["upstream_language"]
    end

    def test_an_empty_line_mints_nothing
      d = doc("btv1b8600164t")
      assert_equal 80, d.size, "81 TextLines, one empty"
      assert_equal (0...d.size).to_a, d.map(&:sequence)
    end

    def test_fetch_reads_the_incunable_repository
      calls = []
      adapter = ADAPTER.new
      adapter.define_singleton_method(:git_fetch!) { |**kwargs| calls << kwargs }
      adapter.fetch("/tmp/x")
      assert_equal(["https://github.com/Gallicorpora/HTR-incunable-15e-siecle"], calls.map { |c| c[:repo_url] })
    end
  end
end
