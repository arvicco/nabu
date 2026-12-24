# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# ParsiPy's Middle Persian stem table: stems in transcription paired with
# Pahlavi spellings in transliteration, read as two pal shelves (keyed each
# way) so either notation finds the other. Dictionary-shaped; the passage
# conformance checks are mirrored here.
class ParsipyStemsTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("parsipy-stems")
  URL = Nabu::Adapters::ParsipyStems::FILE_URL

  def adapter = Nabu::Adapters::ParsipyStems.new
  def documents = adapter.discover(FIXTURES).to_h { |ref| [ref.metadata["dictionary"], adapter.parse(ref)] }
  def find(slug, id) = documents.fetch(slug).find { |e| e.entry_id == id } || flunk("#{slug} #{id} missing")

  def test_manifest_quotes_the_mit_licence_and_states_the_derivation
    manifest = adapter.manifest
    assert_equal "parsipy-stems", manifest.id
    assert_includes manifest.license, "Copyright (c) 2025 OpenSciLab"
    assert_includes manifest.license, "Machine-derived"
    assert_equal "open", manifest.license_class
    assert_equal :dictionary, Nabu::Adapters::ParsipyStems.content_kind
  end

  def test_registry_row_is_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["parsipy-stems"] || flunk("config/sources/ must register parsipy-stems")
    assert_equal Nabu::Adapters::ParsipyStems, entry.adapter_class
    assert entry.wired, "wired after the verified first sync"
  end

  def test_discover_yields_both_shelves_on_the_one_file
    assert_equal %w[parsipy-stems:stems.csv parsipy-spellings:stems.csv], adapter.discover(FIXTURES).map(&:id)
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_census_counts_rows_skips_and_distinct_pairs
    assert_equal({ rows: 40, skipped: 1, pairs: 38 }, adapter.census(FIXTURES))
    assert_equal 31, documents.fetch("parsipy-stems").size
    assert_equal 38, documents.fetch("parsipy-spellings").size
  end

  def test_a_stem_lists_its_spellings_in_file_order
    nam = find("parsipy-stems", "nām")
    assert_equal "pal", nam.language
    assert_nil nam.gloss, "no meanings upstream — nil is honest"
    assert_equal "Pahlavi spellings: ŠM · nʾm · nym", nam.body
    assert_equal "Pahlavi spellings: hlt · hlt' · ]hlt", find("parsipy-stems", "xrad").body,
                 "the empty-spelling row is skipped, the bracketed one kept verbatim"
  end

  def test_a_spelling_finds_its_stem_and_padded_cells_merge
    assert_equal "Stems: āmad", find("parsipy-spellings", "YATWNtn").body
    assert_equal "Stems: mardōm", find("parsipy-spellings", "ANŠWTAʾ").body, "' ANŠWTAʾ' and 'ANŠWTAʾ' are one"
  end

  def test_output_is_nfc_and_ids_unique
    documents.each_value do |doc|
      ids = doc.map(&:entry_id)
      assert_equal ids.uniq, ids
      doc.each { |e| assert e.headword.unicode_normalized?(:nfc) }
    end
    avestan = documents.fetch("parsipy-stems").find { |e| e.headword.start_with?("vīspå") }
    refute_nil avestan, "the Avestan formula upstream lists as a stem rides as it stands"
    assert avestan.headword.unicode_normalized?(:nfc), "upstream's non-NFC cell is normalized at the boundary"
  end

  def test_fetch_pins_the_commit_raw_file
    assert_includes URL, Nabu::Adapters::ParsipyStems::COMMIT
    stub_request(:get, URL).to_return(status: 200, body: File.binread(File.join(FIXTURES, "stems.csv")))
    Dir.mktmpdir do |workdir|
      assert_instance_of Nabu::FetchReport, adapter.fetch(workdir)
      assert File.file?(File.join(workdir, "stems.csv"))
    end
  end

  def test_loading_twice_is_idempotent_and_define_bridges_the_notations
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: "parsipy-stems", name: "ParsiPy stems", adapter_class: "Nabu::Adapters::ParsipyStems",
      license: "MIT", license_class: "open", upstream_url: URL, enabled: false
    )
    loader = Nabu::Store::DictionaryLoader.new(db: db, source: source)
    assert_equal 69, loader.load_from(adapter, workdir: FIXTURES).added
    assert_equal 0, loader.load_from(adapter, workdir: FIXTURES).added

    define = Nabu::Query::Define.new(catalog: db, lila: nil)
    assert_equal ["urn:nabu:dict:parsipy-stems:nām"], define.run("nām", lang: "pal").map(&:urn)
    assert_includes define.run("ŠM", lang: "pal").map(&:urn), "urn:nabu:dict:parsipy-spellings:ŠM"
  end
end
