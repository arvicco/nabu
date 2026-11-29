# frozen_string_literal: true

require "test_helper"

# IRT2021 adapter tests: the edition-less stub skipped by rule, the Latin +
# Neo-Punic dedication (textpart-relative lines, xpu passage language), the
# Latino-Punic record (xpu-Latn), the papyri.info ostrakon (Pleiades/
# GeoNames/TM/HGV ids, CC BY 4.0), the en/fr translation siblings, the EDH
# and EDCS concordance edges, and idempotent loading. Fixtures: four whole
# records (test/fixtures/irt/README.md).
class IrtTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("irt")

  BASE_URNS = %w[urn:nabu:irt:irt0294 urn:nabu:irt:irt1002 urn:nabu:irt:irt1620].freeze
  TRANSLATION_URNS = %w[urn:nabu:irt:irt0294-en urn:nabu:irt:irt0294-fr urn:nabu:irt:irt1002-en].freeze

  def conformance_adapter = Nabu::Adapters::Irt.new(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "irt"
  def conformance_metadata_only?(document) = document.metadata["text_layer"] == "none"

  def parse(urn, translations: false)
    adapter = Nabu::Adapters::Irt.new(translations: translations)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_states_the_in_file_licence_and_the_deposit_licence
    manifest = Nabu::Adapters::Irt.manifest
    assert_equal "irt", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(%r{licenses/by/2\.0/uk}, manifest.license)
    assert_match(%r{licenses/by/4\.0}, manifest.license)
    assert_match(/19312202.*CC BY-NC-SA 4\.0/, manifest.license, "the figshare deposit's licence is recorded")
    assert_equal "epidoc-inscription", manifest.parser_family
    assert_equal ["webapps/ROOT/content/xml/epidoc"], Nabu::Adapters::Irt::SPARSE_PATHS
  end

  def test_discover_skips_the_edition_less_stub_by_rule
    assert_equal BASE_URNS, Nabu::Adapters::Irt.new.discover(FIXTURES).map(&:id)
    assert_equal (BASE_URNS + TRANSLATION_URNS).sort,
                 Nabu::Adapters::Irt.new(translations: true).discover(FIXTURES).map(&:id)
    skips = Nabu::Adapters::Irt.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert skips.clean?
    assert_match(/without an edition div skipped by rule.*IRT0015/, skips.notes.join)
  end

  def test_latin_and_neo_punic_dedication
    document = parse("urn:nabu:irt:irt0294")
    assert_equal 8, document.count
    assert_equal "lat", document.language
    assert_equal "Dedication to Liber Pater", document.title
    assert_equal "urn:nabu:irt:irt0294:i:1", document.first.urn
    assert_equal "Libero Patri sacrum", document.first.text
    punic = document.select { |passage| passage.language == "xpu" }
    assert_equal 4, punic.size, "the Neo-Punic textpart (xml:lang=\"xpu\") keeps its own language"
    assert_equal "urn:nabu:irt:irt0294:ii:1", punic.first.urn
    assert_match(/mᵓš z ṭynᵓ/, punic.first.text)
    assert_includes punic.first.annotations["words"], { "form" => "mᵓš", "lemma" => "mᵓš" }
  end

  def test_latino_punic_record_carries_xpu_latn
    document = parse("urn:nabu:irt:irt1002")
    assert_equal "xpu-Latn", document.language
    assert_equal %w[Iπiu Sat], document.map(&:text)
    assert_equal ["urn:nabu:edcs:69200154"], document.metadata["related"]
  end

  def test_header_axes_are_mined
    meta = parse("urn:nabu:irt:irt0294").metadata
    assert_equal({ "not_before" => 1, "not_after" => 100, "raw" => "First century CE", "evidence" => "language" },
                 meta["date"])
    assert_equal "Lepcis Magna", meta.dig("place", "ancient")
    assert_equal "Punic Market", meta.dig("place", "monument")
    assert_equal "Dedication", meta.dig("facets", "genre", "value")
    assert_equal ["urn:nabu:edh:hd045500"], meta["related"]
  end

  def test_papyri_info_ostrakon_carries_its_gazetteer_and_concordance_ids
    meta = parse("urn:nabu:irt:irt1620").metadata
    assert_equal "344377", meta.dig("place", "pleiades")
    assert_equal "https://www.geonames.org/2220431", meta.dig("place", "geonames")
    assert_equal "Bu Njem", meta.dig("place", "ancient")
    assert_equal "73270", meta["tm"]
    assert_equal "73270", meta["hgv"]
    assert_equal "o.bu.njem;;120", meta["ddb_hybrid"]
    assert_equal %w[tm:73270 hgv:73270], meta["related"]
    assert_equal 253, meta.dig("date", "not_before")
  end

  def test_translation_siblings
    english = parse("urn:nabu:irt:irt0294-en", translations: true)
    assert_equal "eng", english.language
    assert english.first.text.start_with?("i: Sacred to Liber Pater")
    assert_equal({ "corresp" => "i:1" }, english.first.annotations)
    french = parse("urn:nabu:irt:irt0294-fr", translations: true)
    assert_equal "fra", french.language
    assert_match(/Cette statue/, french.first.text)
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "irt", name: "IRT", adapter_class: "Nabu::Adapters::Irt",
                                        license_class: "attribution")
    load = -> { Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true) }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    assert_equal 6, counts.first
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end
end
