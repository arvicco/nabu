# frozen_string_literal: true

require "test_helper"

# AshLI adapter tests: the zip's AshLI/ records taken, the __MACOSX
# AppleDouble packaging skipped by rule, file-name identity, the "Latn"
# edition tag read as Latin, the origin + findspot Pleiades pair, the EAGLE
# object/material facets, the English translations, the pinned ZipFetch
# (WebMock), and idempotent loading. Fixtures: three whole records + one
# AppleDouble specimen (test/fixtures/ashli/README.md).
class AshliTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("ashli")

  BASE_URNS = %w[
    urn:nabu:ashli:an_1836_p_127_191 urn:nabu:ashli:an_1872_1489 urn:nabu:ashli:an_1960_1118
  ].freeze

  def conformance_adapter = Nabu::Adapters::Ashli.new(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "ashli"

  def parse(urn, translations: false)
    adapter = Nabu::Adapters::Ashli.new(translations: translations)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_is_the_zenodo_cc_by_record
    manifest = Nabu::Adapters::Ashli.manifest
    assert_equal "ashli", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/cc-by-4\.0/, manifest.license)
    assert_equal "https://zenodo.org/records/3634973", manifest.upstream_url
    assert_equal :http_zip, Nabu::Adapters::Ashli.remote_probe_strategy
  end

  def test_discover_takes_the_records_and_skips_the_packaging
    assert_equal BASE_URNS, Nabu::Adapters::Ashli.new.discover(FIXTURES).map(&:id)
    assert_equal (BASE_URNS + BASE_URNS.map { |urn| "#{urn}-en" }).sort,
                 Nabu::Adapters::Ashli.new(translations: true).discover(FIXTURES).map(&:id)
    skips = Nabu::Adapters::Ashli.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(/packaging file\(s\) skipped by rule/, skips.notes.join)
  end

  def test_brickstamp_lines_and_consular_date
    document = parse("urn:nabu:ashli:an_1872_1489")
    assert_equal "lat", document.language, "edition xml:lang=\"Latn\" reads as Latin"
    assert_equal ["Doliare ex figlinis Anterotis Caesaris [nostri servi]", "Paetino et Aproniano", "consulibus"],
                 document.map(&:text)
    assert_equal 123, document.metadata.dig("date", "not_before")
    assert_equal 123, document.metadata.dig("date", "not_after")
    assert_equal ["tm:604364"], document.metadata["related"]
    assert_equal "AshLI 186", document.metadata["ashli_number"]
  end

  def test_origin_and_findspot_ride_side_by_side
    meta = parse("urn:nabu:ashli:an_1960_1118").metadata
    assert_equal({ "ancient" => "La Graufesenque", "ref" => "http://pleiades.stoa.org/places/246410",
                   "pleiades" => "246410", "findspot" => "London", "findspot_pleiades" => "79574" }, meta["place"])
    assert_equal "terra sigillata", meta.dig("facets", "material", "value")
    assert_equal "https://www.eagle-network.eu/voc/material/lod/132", meta.dig("facets", "material", "raw")
    refute meta.key?("related"), "an empty TM idno mints no edge"
  end

  def test_english_translation_sibling
    english = parse("urn:nabu:ashli:an_1960_1118-en", translations: true)
    assert_equal "eng", english.language
    assert_equal "By the hand of Fuscus.", english.first.text
    assert_equal({ "corresp" => "1" }, english.first.annotations)
  end

  def test_fetch_verifies_the_release_pin
    Dir.mktmpdir do |dir|
      zip = File.join(dir, "other.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "AshLI", chdir: FIXTURES)
      workdir = File.join(dir, "ashli")
      FileUtils.mkdir_p(workdir)
      stub_request(:get, Nabu::Adapters::Ashli::ZIP_URL).to_return(status: 200, body: File.binread(zip))
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Ashli.new.fetch(workdir) }
      assert_match(/misses the release sha256 pin/, error.message)
      assert_empty Dir.children(workdir), "a pin miss touches nothing"
    end
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "ashli", name: "AshLI", adapter_class: "Nabu::Adapters::Ashli",
                                        license_class: "attribution")
    load = -> { Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true) }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    assert_equal [6, 6 + 3 + 1 + 3], counts
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end
end
