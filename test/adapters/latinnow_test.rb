# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# LatinNow adapter tests: the inscribed-objects table of the LatinNow
# project's data release (github LatinNow/LatinNowProjectData) — one
# tab-delimited row per object, streamed by byte offset; the collections
# already held first-party (EDCS, EDH, RIG via riig) and the text-less
# rows skipped by rule; the place table joined for Pleiades/TM/GeoNames/
# Wikidata refs and the identifier table for the cross-database ids.
# Fixtures are whole rows cut byte-for-byte from the real tables
# (test/fixtures/latinnow/README.md).
class LatinnowTest < Minitest::Test
  include AdapterConformance

  ADAPTER = Nabu::Adapters::Latinnow
  FIXTURES = Nabu::TestSupport.fixtures("latinnow")
  OBJECTS = File.join(FIXTURES, ADAPTER::OBJECTS_FILE)

  URNS = %w[300066 300002 300262 117638 172478 175259 205068 100006 117367 282141
            161558 157519 219625 154887].map { |id| "urn:nabu:latinnow:#{id}" }.freeze

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "latinnow"
  end

  def parse_id(id)
    adapter = conformance_adapter
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:latinnow:#{id}" }
    refute_nil ref, "no ref for #{id}"
    adapter.parse(ref)
  end

  # --- manifest, registry, fetch cone -----------------------------------------

  def test_manifest_credits_the_project_and_its_third_party_collections
    manifest = ADAPTER.manifest
    assert_equal "latinnow", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/CC-BY-4\.0/, manifest.license)
    assert_match(/LatinNow/, manifest.license)
    assert_match(/third-party/, manifest.license, "the aggregation is declared, not hidden")
    assert_equal "https://github.com/LatinNow/LatinNowProjectData", manifest.upstream_url
    assert_equal "latinnow-tsv", manifest.parser_family
  end

  def test_registry_row_is_registered_wired_and_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["latinnow"]
    refute_nil entry
    assert entry.wired, "wired after the verified first sync of 2026-12-13"
    assert_equal "manual", entry.sync_policy
    assert_equal ["epigraphy"], entry.axes
  end

  def test_fetch_uses_a_sparse_cone_of_the_three_tables_and_the_readme
    assert_equal ["LatinNowDB tables/latnow_inscrobj.txt", "LatinNowDB tables/latnow_place.txt",
                  "LatinNowDB tables/latnow_inscrobj_rel_identifier.txt", "/readme.md"], ADAPTER::SPARSE_PATHS
    assert_equal "https://github.com/LatinNow/LatinNowProjectData.git", ADAPTER::REPO_URL
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_yields_one_ref_per_new_text_bearing_object_in_file_order
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_equal URNS, refs.map(&:id)
    ref = refs.first
    slice = File.binread(OBJECTS, ref.metadata.fetch("length"), ref.metadata.fetch("offset"))
    assert_match(/\A300066\t/, slice, "the ref locates its row's bytes")
    assert slice.end_with?("RIB (New)\n")
  end

  def test_held_collections_and_text_less_rows_are_skipped_by_rule
    ids = conformance_adapter.discover(FIXTURES).map(&:id)
    { "100001" => "EDCS — held as edcs", "100014" => "EDH — held as edh",
      "100003" => "RIG — held first-party as riig", "280001" => "Hesperia — no text in the release",
      "118150" => "\"?\" carries no letter", "119774" => "HEp's GR placeholder" }.each do |id, why|
      refute_includes ids, "urn:nabu:latinnow:#{id}", why
    end
  end

  def test_discovery_skips_count_every_rejected_row
    skips = conformance_adapter.discovery_skips(FIXTURES)
    assert_equal 6, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert skips.clean?
    assert_equal ["1 EDCS row (held first-party as edcs)", "1 EDH row (held first-party as edh)",
                  "1 RIG row (held first-party as riig)", "1 row without a text",
                  "1 text without a letter (\"?\": text not given)",
                  "1 GR placeholder (Greek text not transcribed)"], skips.notes
  end

  def test_a_workdir_without_the_tables_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty conformance_adapter.discover(dir).to_a
      assert_equal 0, conformance_adapter.discovery_skips(dir).skipped_by_rule
    end
  end

  def test_an_unexpected_header_is_refused_loudly
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, ADAPTER::TABLES))
      File.write(File.join(dir, ADAPTER::OBJECTS_FILE), "id_code\ttext\n1\tabc\n")
      error = assert_raises(Nabu::ParseError) { conformance_adapter.discover(dir).to_a }
      assert_match(/missing columns/, error.message)
    end
  end

  # --- parse: text and language -----------------------------------------------

  def test_the_flattened_leiden_text_is_the_one_passage
    document = parse_id("300066")
    assert_equal 1, document.size
    passage = document.first
    assert_equal "urn:nabu:latinnow:300066:1", passage.urn
    assert_equal "[N]ẹptu[no] | aram | L(ucius) Aufidius | Pantera | 5 praefect(us) | clas(sis) Brit(annicae)",
                 passage.text
    assert_equal "lat", passage.language
    assert_includes passage.text_normalized, "pantera"
  end

  def test_the_export_newline_escape_becomes_a_line_break
    text = parse_id("282141").first.text
    refute_includes text, "\\n", "the dump's two-character escape is decoded"
    assert text.start_with?("[- - -]ΤΙ φῶς Λιτορίου\n[- - -]ụstino Augustorụṃ\n")
  end

  def test_language_from_the_record_claims_with_latin_and_script_tie_breaks
    { "300066" => "lat", # Latin
      "300262" => "lat", # Latin|Old English — the Latin text carries the record
      "282141" => "lat", # Greek|Latin, Latin letters dominate
      "157519" => "grc", # Greek
      "172478" => "xib", # Iberian
      "175259" => "xce", # Celtiberian|Celtic — the family label yields to the language
      "205068" => "txr", # Tartessian
      "219625" => "ett", # Etruscan|Greek, no Greek letters in the text
      "161558" => "lat" }.each do |id, code| # Celtic|Latin|Transalpine Gaulish
      document = parse_id(id)
      assert_equal code, document.language, id
      assert_equal code, document.first.language, id
    end
  end

  def test_the_language_claims_ride_verbatim
    metadata = parse_id("175259").metadata
    assert_equal %w[Celtiberian Celtic], metadata.fetch("languages")
  end

  # --- parse: metadata and axes -----------------------------------------------

  def test_identity_collection_and_title_from_the_collections_own_number
    document = parse_id("300066")
    assert_equal "RIB 66", document.title
    metadata = document.metadata
    assert_equal "300066", metadata.fetch("latinnow_id")
    assert_equal "RIB (New)", metadata.fetch("collection")
    assert_equal({ "tm" => ["154559"], "rib" => ["66"], "edh" => ["HD069396"], "edcs" => ["EDCS-07800300"] },
                 metadata.fetch("identifiers"))
    assert_equal "HEpOnl 11", parse_id("117638").title
    assert_equal "IGEP213", parse_id("282141").title
    assert_equal "LatinNow 157519", parse_id("157519").title, "no own-collection number → the LatinNow id"
    refute parse_id("154887").metadata.key?("collection"), "a blank collection names nothing"
  end

  def test_dates_ride_the_structured_shape
    assert_equal({ "not_before" => 161, "not_after" => 200 }, parse_id("100006").metadata.fetch("date"))
    assert_equal({ "not_before" => -500, "not_after" => -401 }, parse_id("219625").metadata.fetch("date"))
    assert_equal({ "not_before" => 135, "not_after" => 135, "cert" => "uncertain" },
                 parse_id("300066").metadata.fetch("date"))
    refute parse_id("117638").metadata.key?("date"), "0/0 is upstream's no-date"
    assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("latinnow")
  end

  def test_place_carries_name_gazetteer_refs_and_the_rows_own_point
    place = parse_id("300066").metadata.fetch("place")
    assert_equal({ "ancient" => "Lympne", "pleiades" => "79647", "ref" => "tm:14967 geonames:2643308",
                   "geo" => "51.077762, 1.028078", "association" => "Place-Findspot" }, place)
    bonn = parse_id("157519").metadata.fetch("place")
    assert_equal "tm:24468 geonames:2946447 wikidata:Q586", bonn.fetch("ref")
    tolsum = parse_id("154887").metadata.fetch("place")
    refute tolsum.key?("pleiades"), "no Pleiades id upstream"
    assert_equal "tm:13141 wikidata:Q2067536", tolsum.fetch("ref")
  end

  def test_the_place_lane_reads_the_hash
    meta = parse_id("300066").metadata
    claim = Nabu::Store::TimelineBuilder::MetadataDates.place_claim(meta)
    assert_equal ["Lympne", "pleiades:79647 tm:14967 geonames:2643308", 51.077762, 1.028078], claim
  end

  def test_facets_carry_genre_object_material_province_region_script
    facets = parse_id("282141").metadata.fetch("facets")
    assert_equal({ "values" => ["Funerary: epitaph"] }, facets.fetch("genre"))
    assert_equal({ "values" => ["Slab"] }, facets.fetch("object_type"))
    assert_equal({ "values" => ["Stone: Marble"] }, facets.fetch("material"))
    assert_equal({ "value" => "Citerior Tarraconensis" }, facets.fetch("province"))
    assert_equal({ "value" => "Iberian peninsula" }, facets.fetch("region"))
    assert_equal({ "values" => %w[Greek Latin] }, facets.fetch("script"))
    assert_equal({ "values" => ["Text with bilingual phenomena", "Text with bilingual phenomena: Code-switching"] },
                 facets.fetch("multilingualism"))
  end

  def test_not_assigned_placeholders_mint_no_facet
    facets = parse_id("205068").metadata.fetch("facets")
    refute facets.key?("genre"), "(not assigned) is no claim"
    assert_equal({ "values" => ["(unknown)"] }, parse_id("172478").metadata.fetch("facets").fetch("genre"))
  end

  def test_the_genre_labels_fold_onto_the_house_taxonomy
    kinds = Nabu::Kinds.load(classes_path: File.expand_path("../../config/kind_classes.yml", __dir__),
                             map_path: File.expand_path("../../config/kind_map.yml", __dir__))
    assert_equal "genre", kinds.facet_for("latinnow")
    assert_equal ["funerary/epitaph"], kinds.normalize("latinnow", "Funerary: epitaph")
    assert_equal ["dedicatory/votive"], kinds.normalize("latinnow", "Religion: Votive")
    assert_equal ["mark/maker"], kinds.normalize("latinnow", "Production mark")
    assert_equal ["legal/treaty"], kinds.normalize("latinnow", "Tesserae hospitales")
    assert_equal ["boundary/milestone"], kinds.normalize("latinnow", "Place marker: milestone?")
    assert_empty kinds.normalize("latinnow", "Speaking object"), "a form claim, declared deliberate"
  end
end
