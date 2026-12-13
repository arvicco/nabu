# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"

# The Pathyris Topography Database: one pinned Zenodo workbook, read
# in-process through Nabu::Xlsx. The fixture IS the whole pinned xlsx
# (207,609 bytes, CC BY 4.0), beside the record's two rejected grains — its
# README.txt whole and the head of its CSV
# (test/fixtures/pathyris-topography/README.md) — so the counts below are
# the real ones. Fetch runs against a WebMock stub.
class PathyrisTopographyTest < Minitest::Test
  include AdapterConformance

  FIXTURES = File.join(Nabu::TestSupport.fixtures("pathyris-topography"), "release")
  ADAPTER = Nabu::Adapters::PathyrisTopography
  URN = "urn:nabu:pathyris-topography"
  WORKBOOK = "Pathyris_Topography_Database.xlsx"

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "pathyris-topography"
  end

  def documents
    @documents ||= begin
      adapter = ADAPTER.new
      adapter.discover(FIXTURES).map { |ref| adapter.parse(ref) }
    end
  end

  def document(tm_number)
    documents.find { |doc| doc.urn == "#{URN}:tm#{tm_number}" } or flunk "no document tm#{tm_number}"
  end

  def passage(tm_number, record)
    document(tm_number).passages.find { |unit| unit.urn == "#{URN}:tm#{tm_number}:#{record}" } or
      flunk "no record #{record} in tm#{tm_number}"
  end

  # --- manifest and pin -----------------------------------------------------------

  def test_manifest_names_the_zenodo_licence
    manifest = ADAPTER.manifest
    assert_equal "pathyris-topography", manifest.id
    assert_equal "attribution", manifest.license_class
    assert manifest.license.start_with?("CC BY 4.0 — the Zenodo record (https://zenodo.org/records/23000789)")
    assert_includes manifest.credit, "Aneta Skalec"
  end

  def test_the_pin_is_the_record_file
    assert_equal "https://zenodo.org/api/records/23000789/files/Pathyris_Topography_Database.xlsx/content",
                 ADAPTER::FILE_URL
    assert_equal ADAPTER::FILE_SHA256, Digest::SHA256.file(File.join(FIXTURES, WORKBOOK)).hexdigest,
                 "the fixture is the whole pinned file"
  end

  # --- discover: grains -------------------------------------------------------------

  def test_discover_mints_one_document_per_trismegistos_text
    ids = ADAPTER.new.discover(FIXTURES).map(&:id)
    assert_equal 82, ids.size, "upstream's 82 documents"
    assert_equal ["#{URN}:tm302", "#{URN}:tm348"], ids.first(2)
    assert_equal ids.uniq, ids
  end

  def test_the_csv_and_the_readme_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal [2, 0], [skips.skipped_by_rule, skips.unrecognized]
    assert(skips.notes.any? { |note| note.start_with?("Pathyris_Topography_Database.CSV: skipped by rule") })
    assert(skips.notes.any? { |note| note.start_with?("README.txt: skipped by rule") })
  end

  def test_a_stray_file_is_unrecognized_and_an_empty_dir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty ADAPTER.new.discover(dir).to_a
      File.write(File.join(dir, "notes.txt"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal [0, 1], [skips.skipped_by_rule, skips.unrecognized]
    end
  end

  # --- the reconciliation against upstream's own count ----------------------------

  def test_the_workbook_reconciles_to_upstreams_82_documents_and_374_records
    assert_equal(374, documents.sum { |doc| doc.passages.size })
    tally = documents.flat_map(&:passages).map(&:language).tally
    assert_equal({ "grc" => 206, "egy-Egyd" => 168 }, tally)
    assert(documents.all? { |doc| doc.metadata["date"] }, "every document carries its typed date")
    assert(documents.all? { |doc| doc.metadata.dig("place", "ancient") == "Pathyris" })
  end

  def test_inventory_numbers_shed_their_float_artefacts
    inventories = documents.flat_map(&:passages).map { |unit| unit.annotations["inventory"] }
    assert_equal 374, inventories.uniq.size
    assert_includes inventories, "5.1", "5.0999999999999996 in the workbook"
    assert(inventories.none? { |inv| inv.match?(/\d{3,}\z/) })
    assert_equal "#{URN}:tm126:1", passage(126, 1).urn
    assert_equal "5.1", passage(126, 1).annotations["inventory"]
    # a two-digit record number survives as written: 61.10 is not 61.1
    longest = document(1488)
    assert_equal 40, longest.passages.size
    picked = longest.passages.values_at(0, 9, 39).map { |unit| unit.annotations["inventory"] }
    assert_equal %w[61.1 61.10 61.40], picked
    assert_equal "#{URN}:tm1488:10", longest.passages[9].urn
  end

  # --- parse ----------------------------------------------------------------------

  def test_a_demotic_document_carries_its_date_place_and_records
    doc = document(302)
    assert_equal "Acta Orientalia 25 (1960), p. 296-297", doc.title
    assert_equal "egy-Egyd", doc.language
    meta = doc.metadata
    assert_equal "1", meta["pathyris_document"]
    assert_equal "https://www.trismegistos.org/text/302", meta["tm_text"]
    assert_equal({ "not_before" => -120, "not_after" => -120, "raw" => "BC 120 Oct 2" }, meta["date"])
    assert_equal "Pathyris", meta.dig("place", "ancient")
    assert_equal %w[tm 1628], Nabu::PlaceRefs.ids(meta.dig("place", "ref")).first
    assert_equal 5, doc.passages.size
    assert_includes meta["archives"], "https://www.trismegistos.org/archive/493"
    assert_equal "sale", meta.dig("facets", "genre", "value")

    first = doc.passages.first
    assert_equal "#{URN}:tm302:1", first.urn
    assert first.text.start_with?("1–4: Gl-hb tȝ Pa-tȝ.wy tȝ nty ḏd Ppws sȝ Ḥwn")
    notes = first.annotations
    assert_equal "1.1", notes["inventory"]
    assert notes["translation"].start_with?("Kalibis, daughter of Patous, is the one who speaks to Pepes")
    assert_equal "Vacant plot (sale)", notes["category"]
    assert_equal "Demotic", notes["language_label"]
    refute notes.key?("location"), "upstream's 'Not given' is an absence"
    assert_includes notes["tags"], "wooden tablet"
  end

  def test_a_greek_record_carries_its_quarter_and_trismegistos_links
    unit = passage(126, 2)
    assert_equal "grc", unit.language
    assert unit.text.start_with?("i, 1–7: ἀπέδοτο Τανεμιεὺς καὶ Σαλῆς")
    assert_equal "Western quarter", unit.annotations["location"]
    refute unit.annotations.key?("translation"), "a blank translation mints nothing"
    person = passage(348, 1)
    assert_equal ["11644"], person.annotations["tm_persons"]
  end

  def test_a_bilingual_excerpt_is_demotic_first_and_names_both_languages
    unit = passage(329, 1)
    assert_equal "egy-Egyd", unit.language
    assert_equal %w[egy-Egyd grc], unit.annotations["languages"]
    assert_equal "North-Eastern quarter", unit.annotations["location"]
  end

  def test_a_record_without_its_trismegistos_link_joins_its_document
    doc = document(119)
    assert_equal "73", doc.metadata["pathyris_document"]
    assert_equal doc.passages.size, doc.passages.map(&:urn).uniq.size
    assert_includes doc.passages.map { |unit| unit.annotations["inventory"] }, "73.2"
  end

  # --- fetch ------------------------------------------------------------------------

  def test_fetch_lands_the_pinned_file
    body = File.binread(File.join(FIXTURES, WORKBOOK))
    stub_request(:get, ADAPTER::FILE_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new.fetch(dir)
      assert_equal ADAPTER::FILE_SHA256, report.sha
      assert_equal 82, ADAPTER.new.discover(dir).count
      assert ADAPTER.new.discovery_skips(dir).clean?, "the fetcher's state file is not a stray"
    end
  end

  def test_fetch_rejects_a_drifted_file_with_the_tree_untouched
    stub_request(:get, ADAPTER::FILE_URL).to_return(status: 200, body: "not the workbook")
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
      assert_match(/drifted/, error.message)
      assert_empty Dir.children(dir)
    end
  end

  # --- registry -----------------------------------------------------------------------

  def test_registry_resolves_the_source_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["pathyris-topography"]
    refute_nil entry, "pathyris-topography must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-13"
    assert_includes entry.axes, "egyptian"
  end
end
