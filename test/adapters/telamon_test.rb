# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Telamon adapter tests: discovery over the sparse-cone epidoc/ tree (one
# record per IGBulg number — the superseded draft and the test copy skipped
# by rule), the epidoc-inscription line grain over an honorific base, a
# funerary altar, a two-textpart dedication and a statue base, the bg/en
# translation siblings in both upstream shapes, the bilingual-seg header axes
# (origDate, origin place and findspot through the two authority lists,
# summary genre, inventory), and idempotent loading. Fixtures:
# test/fixtures/telamon/README.md.
class TelamonTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("telamon")

  BASE_URNS = %w[
    urn:nabu:telamon:igbulg-0727 urn:nabu:telamon:igbulg-1008
    urn:nabu:telamon:igbulg-1090 urn:nabu:telamon:igbulg-1140
  ].freeze

  TRANSLATION_URNS = %w[
    urn:nabu:telamon:igbulg-1008-bg urn:nabu:telamon:igbulg-1008-en
    urn:nabu:telamon:igbulg-1140-bg urn:nabu:telamon:igbulg-1140-en
  ].freeze

  def conformance_adapter = Nabu::Adapters::Telamon.new(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "telamon"

  def parse(urn)
    adapter = Nabu::Adapters::Telamon.new(translations: true)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_states_the_publications_licence_and_the_platforms
    manifest = Nabu::Adapters::Telamon.manifest
    assert_equal "telamon", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/Licensed under Creative Commons Attribution-NonCommercial 4\.0 International/, manifest.license)
    assert_match(%r{Apache License 2\.0 of the EFES/Kiln platform}, manifest.license)
    assert_equal "epidoc-inscription", manifest.parser_family
    assert_equal "https://github.com/DHLabUniSofia/Telamon-EFES", manifest.upstream_url
  end

  def test_fetch_is_a_sparse_cone_over_the_records_and_the_two_place_lists
    assert_equal ["/webapps/ROOT/content/xml/epidoc/",
                  "/webapps/ROOT/content/xml/authority/findsp.xml",
                  "/webapps/ROOT/content/xml/authority/origloc.xml"], Nabu::Adapters::Telamon::SPARSE_PATHS
    assert_equal({ requests: 1, delay: 0.0 }, Nabu::Adapters::Telamon.fetch_declaration)
  end

  def test_discover_mints_one_ref_per_igbulg_number_and_translation_siblings_when_on
    assert_equal BASE_URNS, Nabu::Adapters::Telamon.new.discover(FIXTURES).map(&:id)
    assert_equal (BASE_URNS + TRANSLATION_URNS).sort,
                 Nabu::Adapters::Telamon.new(translations: true).discover(FIXTURES).map(&:id)
  end

  def test_the_new_revision_wins_and_the_rejected_grains_are_skipped_by_rule
    ref = Nabu::Adapters::Telamon.new.discover(FIXTURES).find { |r| r.id.end_with?("igbulg-1090") }
    assert_equal "III_1090_new.xml", File.basename(ref.path)
    skips = Nabu::Adapters::Telamon.new.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_equal ["III_1090.xml: superseded by its _new revision — skipped by rule",
                  "II_727_test.xml: an encoder's test copy — skipped by rule"].sort, skips.notes.sort
  end

  def test_record_ids_follow_the_igbulg_number
    id = ->(name) { Nabu::Adapters::TelamonEpidocParser.record_id("/x/#{name}") }
    assert_equal "igbulg-1090", id.call("III_1090_new.xml")
    assert_equal "igbulg-0727", id.call("II_0727.xml")
    assert_equal "igbulg-1401bis", id.call("III_1401bis_new.xml")
    assert_equal "igbulg-5407", id.call("V_5407_new.xml")
  end

  def test_the_honorific_base_reads_line_by_line_with_leiden_brackets
    doc = parse("urn:nabu:telamon:igbulg-0727")
    assert_equal "grc", doc.language
    assert_equal "Honorary inscription for Marcus Aurelius from Discoduraterae", doc.title
    assert_equal 11, doc.passages.size
    assert_equal "Ἀγαθῇ τύχῃ.", doc.passages.first.text
    assert_equal "urn:nabu:telamon:igbulg-0727:11", doc.passages.last.urn
    assert_equal "⟦ Ἀσελλίου Αἰμ[…] αν[…]⟧.", doc.passages.last.text
    assert_includes doc.passages.first.annotations["words"], { "form" => "τύχῃ.", "lemma" => "τύχη" }
  end

  def test_the_header_axes_are_mined
    meta = parse("urn:nabu:telamon:igbulg-0727").metadata
    assert_equal({ "not_before" => 175, "not_after" => 180, "cert" => "high", "evidence" => "titulature",
                   "raw" => "175 - 180 AD" }, meta["date"])
    assert_equal({ "ancient" => "Discoduraterae", "ancient_ref" => "origloc.xml#Discoduraterae",
                   "modern" => "Gostilica", "modern_ref" => "findsp.xml#Gost", "pleiades" => "216803",
                   "geonames" => "http://www.geonames.org/732874/gostilica.html" }, meta["place"])
    assert_equal({ "value" => "honorary inscription for emperor - prose", "raw" => "doc2-1p" },
                 meta["facets"]["genre"])
    assert_equal({ "value" => "limestone", "raw" => "material.xml#l" }, meta["facets"]["material"])
    assert_equal ["Georgi Mihailov", "Nikolay Sharankov"], meta["editors"]
    refute meta.key?("inventory"), "the record's '-' inventory placeholders are no inventory"
  end

  def test_an_undated_record_carries_no_date_and_the_findspot_list_gives_pleiades
    meta = parse("urn:nabu:telamon:igbulg-1008").metadata
    refute meta.key?("date"), "the template's empty origDate is no date"
    assert_equal "Philippopolis", meta["place"]["ancient"]
    assert_equal "Plovdiv", meta["place"]["modern"]
    assert_equal "216927", meta["place"]["pleiades"]
  end

  # III_1401_new.xml's shape: quantity instead of bounds, the year in the
  # English seg only.
  def test_a_boundless_origdate_reads_its_plain_english_year
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "webapps"), dir)
      path = File.join(dir, "webapps/ROOT/content/xml/epidoc/II_0727.xml")
      File.write(path, File.read(path).sub('notBefore="0175" notAfter="0180" cert="high" evidence="titulature"',
                                           'evidence="prosopography reign" quantity="222"')
                                      .sub("175 - 180 AD", "222 AD"))
      adapter = Nabu::Adapters::Telamon.new
      date = adapter.parse(adapter.discover(dir).find { |r| r.id.end_with?("0727") }).metadata["date"]
      assert_equal({ "evidence" => "prosopography reign", "raw" => "222 AD", "not_before" => 222,
                     "not_after" => 222, "basis" => "prose" }, date)
    end
  end

  def test_the_two_textpart_dedication_cites_textpart_lines
    doc = parse("urn:nabu:telamon:igbulg-1090")
    assert_equal(%w[above:1 below:1 below:2 below:3],
                 doc.passages.map { |p| p.urn.delete_prefix("urn:nabu:telamon:igbulg-1090:") })
    assert_equal "Βειθυς Αυλουζενεος κ[αὶ Φ]ακέτης Ἀσκα", doc.passages[1].text
    assert_equal({ "repository" => "National Archaeological Institute with Museum", "number" => "1635" },
                 doc.metadata["inventory"])
    refute doc.metadata["place"].key?("ancient"), "an empty origloc ref names no ancient place"
  end

  def test_translation_siblings_read_the_seg_pair_and_the_per_div_shape
    bg = parse("urn:nabu:telamon:igbulg-1008-bg")
    en = parse("urn:nabu:telamon:igbulg-1008-en")
    assert_equal %w[bul eng], [bg.language, en.language]
    assert_equal "Зоил, син на Марк, от Никомедия. Живял 30 години.", bg.passages.first.text
    assert_equal "Zoil, son of Marcus, from Nikomedia, lived 30 years", en.passages.first.text
    assert_equal({ "corresp" => "1" }, en.passages.first.annotations)
    assert_match(/— Bulgarian translation\z/, bg.title)
    per_div = parse("urn:nabu:telamon:igbulg-1140-en")
    assert_equal "To the most prominent deities Asclepius and Hygia Zimidrenski.", per_div.passages.first.text
  end

  def test_the_date_rides_the_structured_lane
    assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["telamon"]
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "telamon", name: "Telamon", adapter_class: "Nabu::Adapters::Telamon",
                                        license_class: "nc")
    load = lambda {
      Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true)
    }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal 8, counts.first, "4 records + 4 translation siblings"
    revisions = catalog[:documents].select_hash(:urn, :revision)
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end
end
