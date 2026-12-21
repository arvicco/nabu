# frozen_string_literal: true

require "test_helper"

# Geste adapter tests: one document per TEI file of the corpus's xml_gold/
# (reviewed annotation) and xml_silver/ (unreviewed) folders, one passage
# per verse line; the reviewed lemma/pos/msd tokens index gold, a silver
# file's on the silver tier; the header's composition date (its own class),
# composition region, Jonas work number and declared language ride the
# document; the working sources, tsv/txt exports and the superseded Otinel
# copy are skipped by rule; the fetch is a local git clone (no network).
# Fixtures: test/fixtures/geste/README.md.
class GesteTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("geste")

  URNS = %w[
    urn:nabu:geste:ed_GarLorrBe2 urn:nabu:geste:transcr_GarLorr_X
    urn:nabu:geste:ed_CroisBaudriM2 urn:nabu:geste:ed_OtinG_pos
  ].freeze

  def conformance_adapter = Nabu::Adapters::Geste.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "geste"

  def parse(urn, workdir: FIXTURES)
    adapter = Nabu::Adapters::Geste.new
    adapter.parse(adapter.discover(workdir).find { |ref| ref.id == urn })
  end

  def test_manifest_is_the_attribution_licensed_repository
    manifest = Nabu::Adapters::Geste.manifest
    assert_equal "geste", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/domaine public/, manifest.license)
    assert_match(/CC BY-SA 4\.0/, manifest.license)
    assert_equal "https://github.com/Jean-Baptiste-Camps/Geste", manifest.upstream_url
    assert_equal "geste-tei", manifest.parser_family
  end

  def test_discover_takes_the_gold_then_the_silver_files
    refs = Nabu::Adapters::Geste.new.discover(FIXTURES).to_a
    assert_equal URNS, refs.map(&:id)
    assert_equal(%w[gold gold silver silver], refs.map { |ref| ref.metadata["annotation"] })
  end

  def test_every_rejected_grain_is_skipped_by_rule
    skips = Nabu::Adapters::Geste.new.discovery_skips(FIXTURES)
    assert_equal 4, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(/1 working source file/, notes)
    assert_match(/1 tsv export/, notes)
    assert_match(/1 plain-text export/, notes)
    assert_match(/1 superseded copy/, notes)
  end

  def test_the_superseded_otinel_copy_is_taken_when_its_successor_is_absent
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "xml_silver"))
      FileUtils.cp(File.join(FIXTURES, "xml_silver/ed_OtinG.xml"), File.join(dir, "xml_silver"))
      assert_equal ["urn:nabu:geste:ed_OtinG"], Nabu::Adapters::Geste.new.discover(dir).map(&:id)
      assert_equal 0, Nabu::Adapters::Geste.new.discovery_skips(dir).skipped_by_rule
    end
  end

  def test_a_gold_edition_with_its_header_axes
    document = parse("urn:nabu:geste:ed_GarLorrBe2")
    assert_equal "fro", document.language
    assert_equal "Garin le Lorrain — Extraits du ms. de Berne 113: numérisation de l'édition Bertoni", document.title
    assert_equal 14, document.size
    first = document.first
    assert_equal "urn:nabu:geste:ed_GarLorrBe2:1", first.urn
    assert_equal "Cil li respont deu merci belement", first.text
    assert_equal 6, first.annotations["tokens"].size
    refute first.annotations.key?("lemma_tier"), "a reviewed file indexes on the source's gold default"
    meta = document.metadata
    assert_equal "5643", meta["jonas"]
    assert_equal "gold", meta["annotation"]
    assert_equal "xml_gold/ed_GarLorrBe2.xml", meta["file"]
    assert_equal({ "not_before" => 1175, "not_after" => 1200, "raw" => "1175-1200", "class" => "composition",
                   "basis" => "dateComposition (DEAF, cert unknown)" }, meta["date"])
    assert_equal "traits champ. et pic", meta["composition_place"]
    refute meta.key?("place"), "a mix of dialect traits names no single region"
    assert_equal({ "language" => { "value" => "fro" } }, meta["facets"])
    assert_equal "Berne, Burgerbibliothek, 113", meta["manuscript"]
  end

  def test_the_allographetic_transcription_is_its_own_document_of_the_same_work
    document = parse("urn:nabu:geste:transcr_GarLorr_X")
    assert_equal 40, document.size
    assert_equal "transcr", document.metadata["type"]
    assert_equal "5643", document.metadata["jonas"]
    refute document.metadata.key?("facets"), "the file declares no langUsage"
    assert_equal "devant vaunuble a Rigaus siege mis", document.first.text
  end

  def test_an_anglo_norman_silver_file
    document = parse("urn:nabu:geste:ed_CroisBaudriM2")
    assert_equal "fro", document.language
    assert_equal 145, document.size
    meta = document.metadata
    assert_equal "silver", meta["annotation"]
    assert_equal({ "language" => { "value" => "xno" } }, meta["facets"])
    assert_equal "anglo-normand", meta["composition_place"]
    refute meta.key?("place")
    assert(document.none? { |passage| passage.annotations.key?("tokens") })
  end

  def test_an_untyped_creation_date_dates_the_otinel_edition
    meta = parse("urn:nabu:geste:ed_OtinG_pos").metadata
    assert_equal({ "not_before" => 1250, "not_after" => 1270,
                   "raw" => "Pas beaucoup posterieure à la première moitié du XIIIe siècle",
                   "class" => "composition",
                   "basis" => "untyped creation date (#Guessard #Michelant, cert medium)" }, meta["date"])
    assert_equal "11095", meta["jonas"]
  end

  def test_a_silver_files_lemmas_index_on_the_silver_tier
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "xml_silver"))
      FileUtils.cp(File.join(FIXTURES, "xml_gold/ed_GarLorrBe2.xml"), File.join(dir, "xml_silver"))
      document = parse("urn:nabu:geste:ed_GarLorrBe2", workdir: dir)
      assert_equal "silver", document.metadata["annotation"]
      assert(document.all? { |passage| passage.annotations["lemma_tier"] == "silver" })
    end
  end

  def test_composition_regions_fold_to_places_only_when_one_region_is_named
    place = Nabu::Adapters::Geste.method(:place_for)
    assert_equal "Picardie", place.call("pic.")
    assert_equal "Picardie", place.call("Picardie")
    assert_equal "Champagne", place.call("champ.sept.")
    assert_equal "Lorraine?", place.call("Lorr. ?")
    assert_equal "Sicile?", place.call("Sicile?")
    assert_equal "Flandre", place.call("flandr.")
    assert_nil place.call("traits champ. et pic")
    assert_nil place.call("Sud-Est")
    assert_nil place.call("inconnue")
    assert_nil place.call(nil)
  end

  # --- fetch (local git only, no network) ---------------------------------------

  def test_fetch_clones_the_repository
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      FileUtils.cp_r(File.join(FIXTURES, "xml_gold"), upstream)
      FileUtils.cp_r(File.join(FIXTURES, "dtd"), upstream)
      git(upstream, "init", "-q")
      git(upstream, "add", ".")
      git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
      adapter = Nabu::Adapters::Geste.new
      adapter.define_singleton_method(:repo_url) { upstream }
      workdir = File.join(root, "work")
      report = adapter.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_equal URNS.first(2), adapter.discover(workdir).map(&:id)
    end
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "geste", name: "Geste", adapter_class: "Nabu::Adapters::Geste",
                                        license_class: "attribution")
    load = lambda {
      Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true)
    }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    assert_equal [4, 14 + 40 + 145 + 31], counts
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_geste_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["geste"]
    refute_nil entry
    assert_equal Nabu::Adapters::Geste, entry.adapter_class
    refute entry.wired, "registered unwired until the first sync is verified"
    assert_equal Nabu::Adapters::Geste.manifest, entry.manifest
  end

  private

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
