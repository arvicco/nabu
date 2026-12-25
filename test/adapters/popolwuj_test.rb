# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::Popolwuj: the Popol Wuj in K'iche' from the Multepal TEI
# of Ximénez's copy (Newberry Ayer MS 1515), with his Spanish column as a
# sibling. Fixture: the edition file trimmed to seven paragraphs per column
# (p01, p02, p03, p16, p88 and the two unnumbered paragraphs after p88).
class PopolwujTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("popolwuj")
  URN = "urn:nabu:popolwuj:ximenez"
  ES = "urn:nabu:popolwuj:ximenez-es"

  def adapter = Nabu::Adapters::Popolwuj.new
  def conformance_adapter = adapter
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "popolwuj"

  def parsed(urn)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_quotes_the_mit_licence
    manifest = adapter.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/Copyright \(c\) 2018 Multepal/, manifest.license)
    assert_equal "multepal-tei", manifest.parser_family
  end

  def test_discover_yields_the_kiche_text_and_the_spanish_sibling
    refs = adapter.discover(FIXTURES).to_a
    assert_equal [URN, ES], refs.map(&:id)
    assert_equal "translation", refs.last.metadata["kind"]
  end

  def test_the_kiche_paragraphs_read_as_the_manuscript_writes_them
    document = parsed(URN)
    assert_equal "quc", document.language
    keys = document.passages.map { |p| p.urn.delete_prefix("#{URN}:") }
    assert_equal %w[p01 p02 p03 p16 p88 p88.1 p88.2], keys
    first, second = document.passages.first(2)
    assert_equal "ARE V XE OHER Ꜩih varal Quiche vbi.", first.text, "the marginal chapter head is not text"
    assert_equal({ "folio" => "1r", "line" => "1" }, first.annotations.slice("folio", "line"))
    assert second.text.start_with?("Varal xchicaꜩibah vi xchicatiquiba vi oher ꜩih,"),
           "the hyphenated line end joins the word again: #{second.text[0, 60]}"
    refute_includes second.text, "–"
    assert_equal "1r", second.annotations["folio"]
    assert_equal "1v", second.annotations["folio_end"]
    assert_includes second.annotations["topics"], "TZ'AQOL"
  end

  def test_struck_text_is_left_out
    text = parsed(URN).passages.find { |p| p.urn.end_with?(":p16") }.text
    assert_includes text, "xbalan que xcacamuh",
                    "the struck p is dropped (the line break xbalan|que carries no hyphen): #{text}"
  end

  def test_abbreviations_stay_as_written_with_the_expansion_beside
    passages = parsed(URN).passages + parsed(ES).passages
    expanded = passages.flat_map { |p| p.annotations.fetch("expansions", []) }
    refute_empty expanded
    assert(expanded.all? { |pair| pair["abbr"] && pair["expan"] })
  end

  def test_the_spanish_column_pairs_by_the_same_keys
    document = parsed(ES)
    assert_equal "spa", document.language
    assert_equal "translation", document.metadata["kind"]
    keys = document.passages.map { |p| p.urn.delete_prefix("#{ES}:") }
    assert_equal %w[p01 p02 p03 p16 p88 p88.1 p88.2], keys
    assert document.passages.first.text.start_with?("ESTE ES EL PRINCIPIO DE LAS antiguas historias")
  end

  def test_the_kiche_text_is_dated_to_its_composition_and_names_the_copy
    metadata = parsed(URN).metadata
    assert_equal 1554, metadata.dig("date", "not_before")
    assert_equal 1558, metadata.dig("date", "not_after")
    assert_equal "composition", metadata.dig("date", "class")
    assert_match(/Ayer MS 1515/, metadata["manuscript"])
    assert_match(/1701–1703/, metadata["copy"])
  end

  def test_a_stray_xml_file_is_a_rule_skip
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(FIXTURES, "xom-all-flat-mod-pnums.xml"), dir)
      File.write(File.join(dir, "xom-all-flat-mod-pnums-lbids.xml"), "<TEI/>")
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.skipped_by_rule
      assert_match(/lbids/, skips.notes.first)
      assert_equal 2, adapter.discover(dir).count
    end
  end

  def test_the_fetch_is_a_sparse_clone_of_the_edition_file
    assert_includes Nabu::Adapters::Popolwuj::SPARSE_PATHS, "xom-all-flat-mod-pnums.xml"
    assert_includes Nabu::Adapters::Popolwuj::SPARSE_PATHS, "LICENSE"
  end
end
