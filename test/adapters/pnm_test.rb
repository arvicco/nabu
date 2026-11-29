# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"

# The PNM adapter: Persons and Names of the Middle Kingdom and early New
# Kingdom (Ilin-Tomich, Mainz; Zenodo record 15806808, version 6), one
# pinned MySQL dump read as text through the corph-sql walker. Document =
# inscription, passage = attestation. Fixture: the real dump cut to five
# inscriptions and the rows they join to, every CREATE TABLE kept
# (test/fixtures/pnm/README.md), plus specimens of the two rejected data
# grains (the Turtle export, spellings.tar).
class PnmTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("pnm"), "record")
  DUMP = File.join(FIXTURES, Nabu::Adapters::Pnm::FILENAME)
  URN = "urn:nabu:pnm"

  def conformance_adapter
    Nabu::Adapters::Pnm.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "pnm"
  end

  def adapter
    @adapter ||= Nabu::Adapters::Pnm.new
  end

  def document(number)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == "#{URN}:#{number}" })
  end

  # --- manifest and pin -------------------------------------------------------

  def test_manifest_quotes_the_site_footer_licence
    manifest = Nabu::Adapters::Pnm.manifest
    assert_equal "attribution", manifest.license_class
    assert_equal "corph-sql", manifest.parser_family
    assert_includes manifest.license, "Copyright 2024 Alexander Ilin-Tomich. Content licensed under CC BY 4.0, " \
                                      "except for logos."
  end

  def test_the_pin_is_the_version_6_dump_on_the_zenodo_record
    assert_equal "https://zenodo.org/api/records/15806808/files/Persons%20and%20Names%20of%20the%20Middle" \
                 "%20Kingdom%20Ver%206%202025-07-04.sql/content", Nabu::Adapters::Pnm::DUMP_URL
    assert_equal "40570dca524b15ede7f39b2ea6b7b6fb303885554679fb337ce06a364d532e80",
                 Nabu::Adapters::Pnm::DUMP_SHA256
  end

  def test_fetch_lands_the_dump_and_verifies_the_pin
    body = File.binread(DUMP)
    stub_request(:get, Nabu::Adapters::Pnm::DUMP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      Nabu::Adapters::Pnm.new(dump_sha256: Digest::SHA256.hexdigest(body)).fetch(dir)
      assert_equal body, File.binread(File.join(dir, Nabu::Adapters::Pnm::FILENAME))
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    stub_request(:get, Nabu::Adapters::Pnm::DUMP_URL).to_return(status: 200, body: File.binread(DUMP))
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Pnm.new(dump_sha256: "0" * 64).fetch(dir) }
      assert_match(/re-pin/, error.message)
      refute File.exist?(File.join(dir, Nabu::Adapters::Pnm::FILENAME))
    end
  end

  # --- grains -----------------------------------------------------------------

  def test_discover_mints_one_document_per_inscription_with_an_attested_person
    assert_equal %W[#{URN}:2 #{URN}:7 #{URN}:1993 #{URN}:2647], adapter.discover(FIXTURES).map(&:id)
  end

  def test_rejected_grains_and_personless_inscriptions_skip_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    turtle = "Persons and Names of the Middle Kingdom Ver 6 2025-07-04.ttl: the Turtle"
    assert(skips.notes.any? { |n| n.start_with?(turtle) })
    assert(skips.notes.any? { |n| n.start_with?("spellings.tar: PNG renderings") })
    assert_includes skips.notes, "inscription 3455 (TT 316): attests no person — skipped by rule"
  end

  def test_a_stray_file_is_unrecognized
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "stray.csv"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
    end
  end

  # --- the document -------------------------------------------------------------

  def test_the_inscription_carries_title_genre_script_and_upstream_link
    doc = document(2)
    assert_equal "Louvre C 58", doc.title
    assert_equal "egy", doc.language
    assert_equal "Formula htp-di-nsw.t", doc.metadata["text_content"]
    assert_equal "Hieroglyphs", doc.metadata["script"]
    assert_equal "https://pnm.uni-mainz.de/inscription/2", doc.metadata["url"]
  end

  def test_the_date_is_the_dynasty_band_of_the_sort_codes_with_the_label_raw
    assert_equal({ "not_before" => -1793, "not_after" => -1650, "raw" => "13th Dyn." }, document(2).metadata["date"])
    reign = document(7).metadata["date"]
    assert_equal [-1992, -1794], [reign["not_before"], reign["not_after"]], "Amenemhat III → the 12th Dynasty band"
    assert_equal "Amenemhat III nj-mꜣꜥt-rꜥ jmn-m-ḥꜣt", reign["raw"]
    straddle = document(2647).metadata["date"]
    assert_equal [-1649, -1293], [straddle["not_before"], straddle["not_after"]], "SIP or early 18th Dyn."
  end

  def test_the_period_facet_is_minted_only_inside_one_period
    assert_equal "mk-sip", document(2).metadata.dig("facets", "period", "value")
    assert_equal "nk", document(1993).metadata.dig("facets", "period", "value")
    assert_nil document(2647).metadata["facets"], "a SIP/18th straddle stays bare egy"
  end

  def test_the_place_is_the_provenance_else_the_production_place_with_its_refs
    assert_equal({ "ancient" => "Thebes", "ref" => "https://www.trismegistos.org/place/576",
                   "geo" => "25.730000, 32.600000" }, document(2).metadata["place"])
    esna = document(1993).metadata["place"]
    assert_equal "Esna", esna["ancient"]
    assert_equal "786059", esna["pleiades"]
    assert_equal "Thebes", document(2).metadata["origin"], "the owner's origin rides as metadata only"
  end

  def test_objects_carry_type_material_measures_and_inventory
    object = document(2).metadata["objects"].first
    assert_equal "Stela", object["type"]
    assert_equal({ "height" => 532, "width" => 345 }, object["dimensions_mm"], "upstream 0 = unmeasured")
    assert_equal ["Louvre C 58", "Louvre N 212"], object["inventory"]
  end

  def test_bibliography_in_upstream_order
    assert_equal "Olette-Pelletier 2023, doc. 108 (cp, h, t)", document(2).metadata["bibliography"].first
  end

  # --- the passage ----------------------------------------------------------------

  def test_a_passage_is_the_attestation_titles_then_name
    passage = document(2).passages.first
    assert_equal "#{URN}:2:14", passage.urn
    assert_equal "ḫtmw-bjtj; jmj-rꜣ ꜣḥwt dd-tw", passage.text
    assert_equal "owner", passage.annotations["role"]
    assert_equal "m", passage.annotations["gender"]
  end

  def test_the_passage_annotations_join_spellings_titles_persons_and_bonds
    ann = document(2).passages.first.annotations
    name = { "name" => "dd-tw", "ranke" => "I, 403.21", "spelling_mdc" => "D37:D37-t&w", "classifier" => "A52" }
    assert_equal [name], ann["names"]
    assert_equal({ "title" => "ḫtm.w-bj.tj", "translation" => "sealbearer of the bjtj-king", "ward_fischer" => "1472" },
                 ann["titles"].first)
    assert_equal 769, ann["persons"].first["person"]
    assert_equal "https://pnm.uni-mainz.de/person/769", ann["persons"].first["url"]
    assert_equal [{ "relation" => "ChildOf", "wording" => "ms.n", "of" => "#{URN}:2:817" }], ann["bonds"]
  end

  # --- store: idempotent double-load ------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "pnm", name: "PNM", adapter_class: "Nabu::Adapters::Pnm",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 4, first.added
    assert_equal 0, first.errored
    assert_equal 14, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(Nabu::Adapters::Pnm.new,
                                                                            workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 4, second.skipped, "a byte-identical reload skips every document"
    assert_equal 14, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  def test_registry_row_is_unwired_manual_on_the_egyptian_desk
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["pnm"]
    refute entry.wired
    assert_equal "manual", entry.sync_policy
    assert_includes entry.axes, "egyptian"
  end

  def test_a_generic_spelling_is_no_mdc
    names = document(7).passages.flat_map { |p| p.annotations.fetch("names", []) }
    refute(names.any? { |n| n["spelling_mdc"] == "generic" })
  end
end
