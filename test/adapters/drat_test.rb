# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# DRAT — the Database of Ritual and Alchemical Texts: one pinned Zenodo
# workbook, read in-process through Nabu::Xlsx. The fixture IS the whole
# pinned DRAT.xlsx (916,480 bytes, CC BY 4.0; test/fixtures/drat/README.md),
# so the counts below are the real ones. Documents are metadata-only edition
# items (the kyprianos catalogue shape). Fetch runs against a WebMock stub.
class DratTest < Minitest::Test
  include AdapterConformance

  FIXTURES = File.join(Nabu::TestSupport.fixtures("drat"), "release")
  ADAPTER = Nabu::Adapters::Drat
  URN = "urn:nabu:drat"

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "drat"
  end

  # Every DRAT document is a catalogue record without a text body.
  def conformance_metadata_only?(document)
    document.metadata["text_layer"] == "none"
  end

  def document(slug)
    adapter = ADAPTER.new
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == "#{URN}:#{slug}" })
  end

  def documents
    adapter = ADAPTER.new
    adapter.discover(FIXTURES).map { |ref| adapter.parse(ref) }
  end

  # --- manifest and pin -----------------------------------------------------------

  def test_manifest_names_the_zenodo_licence
    manifest = ADAPTER.manifest
    assert_equal "drat", manifest.id
    assert_equal "attribution", manifest.license_class
    assert manifest.license.start_with?("CC BY 4.0 — the Zenodo record (https://zenodo.org/records/5967736): " \
                                        "license cc-by-4.0")
  end

  def test_the_pin_is_the_record_file
    assert_equal "https://zenodo.org/api/records/5967736/files/DRAT.xlsx/content", ADAPTER::FILE_URL
    assert_equal "5b1eaacf67d4f48f1d7d8452a2c9ba7ddcf30e180759a23a0dde75702a8efb04", ADAPTER::FILE_SHA256
    assert_equal ADAPTER::FILE_SHA256, Digest::SHA256.file(File.join(FIXTURES, "DRAT.xlsx")).hexdigest,
                 "the fixture is the whole pinned file"
  end

  # --- discover: grains ----------------------------------------------------------

  def test_discover_mints_one_document_per_edition_item
    ids = ADAPTER.new.discover(FIXTURES).map(&:id)
    assert_equal 501, ids.size
    assert_equal ["#{URN}:001-pgm-i", "#{URN}:002-pgm-vi-ii"], ids.first(2)
    assert_includes ids, "#{URN}:p-kell-g-i-85a"
    assert_includes ids, "#{URN}:p-kell-g-i-85b"
    assert_equal ids.uniq, ids
  end

  def test_the_info_sheet_skips_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert skips.notes.first.start_with?("DRAT.xlsx!Info: skipped by rule — the workbook's documentation sheet")
  end

  def test_a_stray_file_is_unrecognized_and_an_empty_dir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty ADAPTER.new.discover(dir).to_a
      File.write(File.join(dir, "notes.csv"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal [0, 1], [skips.skipped_by_rule, skips.unrecognized]
    end
  end

  # --- the reconciliation against upstream's own count ----------------------------

  def test_the_distinct_manuscript_marks_are_upstreams_440_texts
    docs = documents
    assert_equal(1362, docs.sum { |doc| doc.metadata["recipe_count"] })
    marked = docs.select { |doc| doc.metadata["distinct_manuscript"] }
    assert_equal 439, marked.size, "440 marks: Meyer and Smith 112 is marked on two of its rows"
    assert_equal 62, docs.size - marked.size
    assert_equal(294, docs.count { |doc| doc.metadata["date"] })
    assert_equal(83, docs.count { |doc| doc.metadata["place"] })
    assert docs.all?(&:empty?), "metadata only — no passages"
  end

  # --- parse ----------------------------------------------------------------------

  def test_an_item_carries_its_recipes_dates_place_and_purposes
    doc = document("001-pgm-i")
    assert_equal "grc", doc.language
    assert_equal "001 PGM I", doc.title
    meta = doc.metadata
    assert_equal "none", meta["text_layer"]
    assert_equal 30, meta["recipe_count"]
    assert_equal({ "not_before" => 301, "not_after" => 500 }, meta["date"].slice("not_before", "not_after"))
    assert meta["date"]["raw"].start_with?("centuries 4, 5 (DRAT's century weights); Brashear 1995: IV/V")
    assert_equal({ "ancient" => "Thebes" }, meta["place"])
    assert_equal "Theban Archive", meta["archive"]
    assert_equal "papyrus", meta.dig("facets", "material", "value")
    assert_equal "formulary", meta.dig("facets", "text_type", "value")
    second = meta["recipes"][1]
    assert_equal "001 PGM I.2", second["recipe"]
    assert_equal "001 PGM I.2.01 [Πνού]θεως  ἱερογραμματέως πάρεδρος (42-194; \"brings down the stars\")",
                 second["title"]
    assert_equal ["Unique"], second["categories"]
    assert_equal "Pnouthis", second["authority"]
    assert_includes meta.dig("facets", "genre", "value").split(" | "), "Divination & Astrology"
  end

  def test_a_bce_century_envelope_is_signed
    # 020 PGM XX: the weight sits in century -1 alone
    assert_equal [-100, -1], document("020-pgm-xx").metadata["date"].values_at("not_before", "not_after")
    # 122 PGM CXXII: centuries -1 and 1 (no year zero)
    assert_equal [-100, 100], document("122-pgm-cxxii").metadata["date"].values_at("not_before", "not_after")
  end

  def test_a_pharaonic_spell_carries_its_period_raw_and_no_envelope
    doc = document("borghouts-015")
    assert_equal "egy", doc.language, "Hieratic → egy"
    refute doc.metadata.key?("date")
    assert_equal "Pharaonic", doc.metadata["period"]
    assert_equal "Borghouts 015", doc.metadata["distinct_manuscript"]
  end

  def test_an_unmarked_item_keeps_its_own_document
    doc = document("borghouts-016")
    refute doc.metadata.key?("distinct_manuscript"), "upstream counts it with Borghouts 015"
    assert_equal "Borghouts 15-21 part of a single ms", doc.metadata["other_notes"]
  end

  def test_the_alchemical_papyri_fold_their_purpose
    meta = document("p-leid-i-397").metadata
    assert_includes meta.dig("facets", "genre", "value").split(" | "), "Alchemy"
    assert_equal 109, meta["recipe_count"]
  end

  # --- fetch ------------------------------------------------------------------------

  def test_fetch_lands_the_pinned_file
    body = File.binread(File.join(FIXTURES, "DRAT.xlsx"))
    stub_request(:get, ADAPTER::FILE_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new.fetch(dir)
      assert_equal ADAPTER::FILE_SHA256, report.sha
      assert_equal 501, ADAPTER.new.discover(dir).count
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

  def test_registry_resolves_the_source_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["drat"]
    refute_nil entry, "drat must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "live since the verified first sync of 2026-11-30"
    assert_equal ADAPTER.manifest, entry.manifest
  end
end
