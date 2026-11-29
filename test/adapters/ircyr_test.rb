# frozen_string_literal: true

require "test_helper"

# IRCyr2020 adapter tests: discovery over the sparse-cone epidoc/ tree, the
# epidoc-inscription line grain (textpart paths, the bilingual la/grc
# boundary marker), the metadata-only record, the en/it/de translation
# siblings, the EFES header axes (envelope date, SLS findspot + GeoNames,
# textType genre, EDH concordance), the empty-availability nc override, and
# idempotent loading. Fixtures: four whole records (test/fixtures/ircyr/
# README.md).
class IrcyrTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("ircyr")
  RECORDS = File.join(FIXTURES, "webapps", "ROOT", "content", "xml", "epidoc")

  BASE_URNS = %w[
    urn:nabu:ircyr:a.68 urn:nabu:ircyr:a.69 urn:nabu:ircyr:b.30 urn:nabu:ircyr:t.433
  ].freeze

  TRANSLATION_URNS = %w[
    urn:nabu:ircyr:a.68-en urn:nabu:ircyr:a.69-en urn:nabu:ircyr:b.30-en
    urn:nabu:ircyr:t.433-de urn:nabu:ircyr:t.433-en urn:nabu:ircyr:t.433-it
  ].freeze

  def conformance_adapter = Nabu::Adapters::Ircyr.new(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "ircyr"

  # B.30's edition holds no text: the parser's own metadata-only marker.
  def conformance_metadata_only?(document) = document.metadata["text_layer"] == "none"

  def parse(urn, translations: false)
    adapter = Nabu::Adapters::Ircyr.new(translations: translations)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_quotes_the_in_file_licence_and_names_the_family
    manifest = Nabu::Adapters::Ircyr.manifest
    assert_equal "ircyr", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(%r{licenses/by/2\.0/uk}, manifest.license)
    assert_match(/CC BY-NC-SA 4\.0/, manifest.license, "the empty-availability records' governing licence is named")
    assert_equal "epidoc-inscription", manifest.parser_family
    assert_equal "https://github.com/kingsdigitallab/ircyr-efes", manifest.upstream_url
  end

  def test_fetch_is_a_sparse_cone_over_the_epidoc_records
    assert_equal ["webapps/ROOT/content/xml/epidoc"], Nabu::Adapters::Ircyr::SPARSE_PATHS
    assert Nabu::Adapters::Ircyr.reference_edges?
    assert_equal "ircyr", Nabu::Adapters::Ircyr.reference_producer(catalog: nil, journal: nil).producer
  end

  def test_discover_mints_one_ref_per_record_and_translation_siblings_when_on
    assert_equal BASE_URNS, Nabu::Adapters::Ircyr.new.discover(FIXTURES).map(&:id)
    assert_equal (BASE_URNS + TRANSLATION_URNS).sort,
                 Nabu::Adapters::Ircyr.new(translations: true).discover(FIXTURES).map(&:id)
  end

  def test_nothing_in_the_cone_is_skipped
    skips = Nabu::Adapters::Ircyr.new.discovery_skips(FIXTURES)
    assert_equal 0, skips.skipped_by_rule
    assert skips.clean?
  end

  def test_bilingual_boundary_marker_cites_textpart_lines_with_their_own_languages
    document = parse("urn:nabu:ircyr:a.68")
    assert_equal 39, document.count
    assert_equal "lat", document.language
    assert_equal "Boundary marker", document.title
    first = document.first
    assert_equal "urn:nabu:ircyr:a.68:a:1", first.urn
    assert_equal "Nero Claudius", first.text
    assert_equal %w[grc lat], document.map(&:language).uniq.sort, "the Greek ab keeps grc"
    greek = document.find { |passage| passage.language == "grc" }
    assert_match(/Νέρων Κλαύδιος/, greek.text)
  end

  def test_break_no_lines_split_at_the_line_end_and_words_carry_lemmas
    document = parse("urn:nabu:ircyr:a.68")
    line4 = document.find { |passage| passage.urn == "urn:nabu:ircyr:a.68:a:4" }
    assert line4.text.end_with?("Cae"), "Cae<lb break=\"no\"/>saris — the print-margin rule"
    words = document.flat_map { |passage| passage.annotations["words"] || [] }
    assert_includes words, { "form" => "filius", "lemma" => "filius" }
  end

  def test_header_axes_are_mined
    meta = parse("urn:nabu:ircyr:a.68").metadata
    assert_equal({ "not_before" => 56, "not_after" => 56, "raw" => "56 CE", "evidence" => "reign" }, meta["date"])
    assert_equal "Apollonia", meta.dig("place", "ancient")
    assert_equal "https://www.slsgazetteer.org/911", meta.dig("place", "ancient_ref")
    assert_equal "Cyrenaica", meta.dig("place", "region")
    assert_equal({ "value" => "Boundary" }, meta.dig("facets", "genre"))
    assert_equal "stele", meta.dig("facets", "object_type", "value")
    assert_equal "051511", meta["edh"]
    assert_equal ["urn:nabu:edh:hd051511"], meta["related"], "the bibliography's EDH link mints the catalog edge"
    geonames = parse("urn:nabu:ircyr:a.69").metadata.dig("place", "geonames")
    assert_equal "http://sws.geonames.org/81584", geonames
  end

  def test_empty_availability_falls_under_the_site_licence
    assert_nil parse("urn:nabu:ircyr:a.68").license_override
    assert_equal "nc", parse("urn:nabu:ircyr:a.69").license_override
    assert_equal "nc", parse("urn:nabu:ircyr:a.69-en", translations: true).license_override,
                 "a translation sibling inherits its record's override"
  end

  def test_textless_edition_is_a_metadata_only_document
    document = parse("urn:nabu:ircyr:b.30")
    assert document.empty?
    assert_equal "none", document.metadata["text_layer"]
    assert_equal 151, document.metadata.dig("date", "not_before")
  end

  def test_translation_siblings_carry_the_prose_anchored_at_the_first_line
    english = parse("urn:nabu:ircyr:a.68-en", translations: true)
    assert_equal "eng", english.language
    assert_equal "Boundary marker — English translation", english.title
    assert_equal %w[urn:nabu:ircyr:a.68-en:p1 urn:nabu:ircyr:a.68-en:p2], english.map(&:urn)
    assert english.first.text.start_with?("Latin: Nero Claudius son of Claudius")
    assert_equal({ "corresp" => "a:1" }, english.first.annotations)
    assert_empty english.to_a.last.annotations
    italian = parse("urn:nabu:ircyr:t.433-it", translations: true)
    assert_equal "ita", italian.language
    assert_equal "Anno 100 - Eu -", italian.first.text
    assert_equal "deu", parse("urn:nabu:ircyr:t.433-de", translations: true).language
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "ircyr", name: "IRCyr", adapter_class: "Nabu::Adapters::Ircyr",
                                        license_class: "attribution")
    load = -> { Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true) }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal [10, 39 + 8 + 2 + 7], counts, "49 edition lines + 7 translation paragraphs"
    revisions = catalog[:documents].select_hash(:urn, :revision)
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end
end
