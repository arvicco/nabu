# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::SyriacaPlaces + the syriaca authority module (the cigs/althurayya
# gazetteer-module mold): Syriaca.org's place records → the "syriaca"
# place-index slice (English, Syriac and Arabic names; the preferred
# point; the syriaca.org id as key) and the syriaca → pleiades/geonames
# crosswalk the records themselves assert. All assertions run against the
# real whole files in test/fixtures/syriaca/.
class SyriacaTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("syriaca")

  def rows
    @rows ||= Nabu::SyriacaPlaces.rows(FIXTURES)
  end

  def row(id)
    rows.find { |r| r.id == id } || flunk("fixture place #{id} not derived")
  end

  def key(name) = Nabu::Pleiades.name_key(name)

  def test_registry_carries_the_module_row_manual_and_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../config/sources", __dir__))
    entry = registry["syriaca"]
    refute_nil entry
    assert_equal "module", entry.kind
    assert_equal "manual", entry.sync_policy
    refute entry.wired, "wired: false until the first real sync is verified"
  end

  def test_manifest_records_the_per_record_cc_by_licence
    manifest = Nabu::Adapters::Syriaca.manifest
    assert_equal "syriaca", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "CC BY 3.0"
    assert_includes manifest.license, "CC BY 4.0"
  end

  def test_discover_yields_no_documents_and_parse_is_unreachable
    adapter = Nabu::Adapters::Syriaca.new
    assert_empty adapter.discover(FIXTURES).to_a, "an authority module mints no documents"
    ref = Nabu::DocumentRef.new(source_id: "syriaca", id: "urn:x", path: "/x")
    assert_raises(Nabu::ParseError) { adapter.parse(ref) }
  end

  def test_fetch_is_the_sparse_gitfetch_cone_over_the_three_record_kinds
    adapter = Nabu::Adapters::Syriaca.new
    captured = nil
    adapter.define_singleton_method(:git_fetch!) { |**kw| captured = kw }
    adapter.fetch("/tmp/nowhere")
    assert_equal "https://github.com/srophe/syriaca-data.git", captured[:repo_url]
    %w[data/places/tei data/persons/tei data/works/tei].each { |path| assert_includes captured[:sparse], path }
    refute(captured[:sparse].any? { |path| path.include?("bibl") }, "the bibliography is not fetched")
  end

  def test_edessa_carries_three_scripts_the_preferred_point_and_its_type
    edessa = row("78")
    assert_equal "Edessa", edessa.title, "the English headword is the title"
    assert_includes edessa.name_keys, "ܐܘܪܗܝ"
    assert_includes edessa.name_keys, "الرها"
    assert_includes edessa.name_keys, key("Urfa")
    assert_includes edessa.name_keys, key("Antiochia Kallirhoe")
    assert_in_delta 37.15, edessa.lat, 0.00001, "the preferred point, not the alternate"
    assert_in_delta 38.8, edessa.lon, 0.00001
    assert_equal ["settlement"], edessa.place_types
    assert_empty edessa.time_periods, "no period vocabulary upstream (declared)"
  end

  def test_names_inside_descriptions_are_not_keys
    refute_includes row("78").name_keys, key("Mesopotamia"),
                    "a placeName inside the abstract names ANOTHER place"
    refute_includes row("78").name_keys, key("Aleppo")
  end

  def test_the_crosswalk_carries_what_the_record_asserts
    assert_equal [%w[pleiades 658457]], row("78").crosswalks
    assert_empty row("1266").crosswalks
  end

  def test_a_merged_record_keeps_its_own_id_and_never_crosswalks_to_itself
    joppa = row("4027")
    assert_equal "Joppa", joppa.title
    assert_includes joppa.name_keys, key("Jaffa"), "the absorbed record's name rides along"
    assert_in_delta 32.0537354, joppa.lat, 0.0000001, "the only point, though not marked preferred"
    assert_equal [%w[pleiades 687931]], joppa.crosswalks,
                 "the deprecated syriaca id (4074) is no equivalence to another gazetteer"
  end

  def test_a_place_without_a_point_keeps_nil_coordinates
    hanere = row("1266")
    assert_equal "Hanere", hanere.title
    assert_nil hanere.lat
    assert_nil hanere.lon
  end

  def test_fixture_census_and_keys_are_nfc
    assert_equal %w[1266 4027 78], rows.map(&:id).sort
    assert(rows.all? { |r| r.name_keys.all? { |k| k == k.unicode_normalize(:nfc) } }, "NFC keys")
  end

  def test_producer_derives_the_slice_and_the_crosswalk
    db = store_test_db
    census = Nabu::SyriacaPlaces::Producer.new(catalog: db).run("syriaca", workdir: FIXTURES)
    assert_equal 3, census.places
    resolver = Nabu::Store::PlaceIndex::Resolver.new(db, gazetteer: "syriaca")
    assert_equal "Edessa", resolver.place("78").title
    assert_equal ["78"], resolver.titled("ܐܘܪܗܝ").map(&:id), "a Syriac toponym resolves"
    assert_equal ["78"], resolver.titled("الرها").map(&:id), "an Arabic toponym resolves"
    pairs = db[:place_crosswalk].where(source: "syriaca").select_map(%i[gazetteer_a id_a gazetteer_b id_b])
    assert_equal [%w[syriaca 4027 pleiades 687931], %w[syriaca 78 pleiades 658457]], pairs.sort
  end

  def test_producer_is_idempotent
    db = store_test_db
    producer = Nabu::SyriacaPlaces::Producer.new(catalog: db)
    counts = lambda do
      [db[:place_index].where(gazetteer: "syriaca").count,
       db[:place_index_names].where(gazetteer: "syriaca").count,
       db[:place_crosswalk].where(source: "syriaca").count]
    end
    producer.run("syriaca", workdir: FIXTURES)
    first = counts.call
    producer.run("syriaca", workdir: FIXTURES)
    assert_equal first, counts.call
  end

  def test_producer_without_the_place_records_is_an_honest_noop
    Dir.mktmpdir do |dir|
      assert_nil Nabu::SyriacaPlaces::Producer.new(catalog: store_test_db).run("syriaca", workdir: dir)
    end
  end

  def test_the_adapter_declares_the_place_producer
    assert Nabu::Adapters::Syriaca.place_index_producer?
    assert_kind_of Nabu::SyriacaPlaces::Producer,
                   Nabu::Adapters::Syriaca.place_index_producer(catalog: store_test_db)
  end
end
