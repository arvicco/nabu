# frozen_string_literal: true

require "test_helper"

# USEP adapter tests: the transcribed/ grain taken, metadata_only/ and
# bib_only/ skipped by rule, file-name identity (the in-file idno spells
# "#02"), the textpart-segmented vase, the transliteration-only Cypriot
# syllabary record (edition segments by @subtype), the USEP taxonomy
# facets, the origin date + Pleiades place, the CC BY 3.0 in-file override
# of the nc source class, the untagged English translations, and
# idempotent loading. Fixtures: four whole transcribed records + one
# specimen of each rejected grain (test/fixtures/usep/README.md).
class UsepTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("usep")

  BASE_URNS = %w[
    urn:nabu:usep:auct.ny.ny.priv.l.02.12.1 urn:nabu:usep:ca.malibu.jpgm.xg.79.ae.16
    urn:nabu:usep:ny.ny.cu.butl.l.39 urn:nabu:usep:ny.ny.mma.g.74.51.2314
  ].freeze
  TRANSLATION_URNS = %w[
    urn:nabu:usep:auct.ny.ny.priv.l.02.12.1-en urn:nabu:usep:ny.ny.cu.butl.l.39-en
    urn:nabu:usep:ny.ny.mma.g.74.51.2314-en
  ].freeze

  def conformance_adapter = Nabu::Adapters::Usep.new(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "usep"
  def conformance_metadata_only?(document) = document.metadata["text_layer"] == "none"

  def parse(urn, translations: false)
    adapter = Nabu::Adapters::Usep.new(translations: translations)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_is_the_non_commercial_class_from_the_site_footer
    manifest = Nabu::Adapters::Usep.manifest
    assert_equal "usep", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/Attribution-NonCommercial-ShareAlike 4\.0 International License/, manifest.license)
    assert_equal "epidoc-inscription", manifest.parser_family
    assert_equal ["xml_inscriptions"], Nabu::Adapters::Usep::SPARSE_PATHS
  end

  def test_discover_takes_the_transcribed_records_and_skips_the_stub_grains
    assert_equal BASE_URNS, Nabu::Adapters::Usep.new.discover(FIXTURES).map(&:id)
    assert_equal (BASE_URNS + TRANSLATION_URNS).sort,
                 Nabu::Adapters::Usep.new(translations: true).discover(FIXTURES).map(&:id)
    skips = Nabu::Adapters::Usep.new.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert skips.clean?
    assert_match(%r{metadata_only/: 1 record\(s\) skipped by rule}, skips.notes.join("\n"))
    assert_match(%r{bib_only/: 1 record\(s\) skipped by rule}, skips.notes.join("\n"))
  end

  def test_latin_epitaph_lines_and_header
    document = parse("urn:nabu:usep:auct.ny.ny.priv.l.02.12.1")
    assert_equal 4, document.count
    assert_equal "lat", document.language
    assert_equal "Hic humatus est.", document.to_a.last.text
    meta = document.metadata
    assert_equal({ "not_before" => 1, "not_after" => 200, "raw" => "first-second century CE",
                   "evidence" => "unspecified" }, meta["date"])
    assert_equal({ "ancient" => "Italy, Rome", "usep_region" => "europe.italy.rome" }, meta["place"])
    assert_equal "funerary.epitaph", meta.dig("facets", "genre", "value")
    assert_equal "stone.marble", meta.dig("facets", "material", "value")
    assert_equal "148295", meta["tm"]
    assert_equal ["tm:148295"], meta["related"]
    assert_equal "epitaph of C. Larcius ((Gaiae)) l. Ianuarius", meta["description"]
    assert_nil document.license_override
  end

  def test_vase_scenes_are_textpart_segments_with_a_pleiades_origin
    document = parse("urn:nabu:usep:ca.malibu.jpgm.xg.79.ae.16")
    assert_equal "und", document.language, "mainLang=\"und\" is upstream's own claim"
    assert_equal "urn:nabu:usep:ca.malibu.jpgm.xg.79.ae.16:interior:1", document.first.urn
    assert_equal "ΗΝΠΧ[…]ΠΧΙ", document.first.text
    assert_equal "579888", document.metadata.dig("place", "pleiades")
    assert_equal(-520, document.metadata.dig("date", "not_before"))
  end

  def test_transliteration_only_record_reads_both_editions_segmented
    document = parse("urn:nabu:usep:ny.ny.mma.g.74.51.2314")
    assert_equal "grc-Cprt", document.language
    assert_equal %w[urn:nabu:usep:ny.ny.mma.g.74.51.2314:transliteration_ltn:1
                    urn:nabu:usep:ny.ny.mma.g.74.51.2314:transliteration_grk:1], document.map(&:urn)
    assert_equal "ta. se. pa. pi. a. se.", document.first.text
    refute document.metadata["date"]&.key?("not_before"),
           "the form's 1..2 placeholder bounds on an \"unknown\" date drop"
    assert_equal "unknown", document.metadata.dig("date", "raw")
  end

  def test_in_file_cc_by_statement_overrides_the_source_class
    assert_equal "attribution", parse("urn:nabu:usep:ny.ny.cu.butl.l.39").license_override
    assert_equal "attribution", parse("urn:nabu:usep:ny.ny.cu.butl.l.39-en", translations: true).license_override
  end

  def test_untagged_translation_divs_are_english
    english = parse("urn:nabu:usep:auct.ny.ny.priv.l.02.12.1-en", translations: true)
    assert_equal "eng", english.language
    assert_equal "Gaius Larcius Ianuarius, freedman of a woman (Larcia), lived fourteen years. " \
                 "He has been buried here.", english.first.text
    assert_equal({ "corresp" => "1" }, english.first.annotations)
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "usep", name: "USEP", adapter_class: "Nabu::Adapters::Usep",
                                        license_class: "nc")
    load = -> { Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true) }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    assert_equal [7, 4 + 10 + 2 + 2 + 3], counts
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end
end
