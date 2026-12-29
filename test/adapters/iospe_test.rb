# frozen_string_literal: true

require "test_helper"

# IOSPE³ adapter tests: discovery over the sparse-cone inscriptions/ tree
# (the shared encoding-desc include skipped by rule; the out-of-cone
# grains never discovered), the epidoc-inscription line grain over a Greek
# decree-oath, a Latin building inscription, a Berezan graffito and a
# Byzantine block with two textparts, the en/ru/uk translation siblings
# (nested textpart paragraphs included), the bilingual-seg header axes
# (envelope date, the template-placeholder date read from the prose,
# origin place → Pleiades and findspot → GeoNames through the authority
# lists, summary genre), and idempotent loading. Fixtures:
# test/fixtures/iospe/README.md.
class IospeTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("iospe")

  BASE_URNS = %w[
    urn:nabu:iospe:1.24 urn:nabu:iospe:2.1.1.15 urn:nabu:iospe:3.100 urn:nabu:iospe:5.38
  ].freeze

  TRANSLATION_URNS = %w[
    urn:nabu:iospe:1.24-en urn:nabu:iospe:1.24-ru
    urn:nabu:iospe:2.1.1.15-en urn:nabu:iospe:2.1.1.15-uk
    urn:nabu:iospe:3.100-en urn:nabu:iospe:3.100-ru
    urn:nabu:iospe:5.38-en urn:nabu:iospe:5.38-ru
  ].freeze

  def conformance_adapter = Nabu::Adapters::Iospe.new(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "iospe"

  def parse(urn, translations: false)
    adapter = Nabu::Adapters::Iospe.new(translations: translations)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_quotes_the_root_licence_and_names_the_family
    manifest = Nabu::Adapters::Iospe.manifest
    assert_equal "iospe", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/MIT License · Copyright \(c\) 2023 King's Digital Lab/, manifest.license)
    assert_match(/Permission is hereby granted, free of charge/, manifest.license)
    assert_equal "epidoc-inscription", manifest.parser_family
    assert_equal "https://github.com/kingsdigitallab/iospe", manifest.upstream_url
  end

  def test_fetch_is_a_sparse_cone_over_the_records_and_the_two_place_lists
    assert_equal ["/kiln/webapps/ROOT/content/xml/tei/inscriptions/",
                  "/kiln/webapps/ROOT/content/xml/tei/alists/origPlace.xml",
                  "/kiln/webapps/ROOT/content/xml/tei/alists/findspot.xml"], Nabu::Adapters::Iospe::SPARSE_PATHS
  end

  def test_discover_mints_one_ref_per_record_and_translation_siblings_when_on
    assert_equal BASE_URNS, Nabu::Adapters::Iospe.new.discover(FIXTURES).map(&:id)
    assert_equal (BASE_URNS + TRANSLATION_URNS).sort,
                 Nabu::Adapters::Iospe.new(translations: true).discover(FIXTURES).map(&:id)
  end

  # Every rejected grain has a pinned specimen: the shared include sits in
  # the cone and is skipped by rule; the bibliography, an index list and a
  # stylesheet sit outside it and are never discovered.
  def test_rejected_grains_are_skipped_by_rule_or_never_discovered
    skips = Nabu::Adapters::Iospe.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert skips.clean?
    assert_match(/encoding-desc\.xml/, skips.notes.join)
    paths = Nabu::Adapters::Iospe.new(translations: true).discover(FIXTURES).map(&:path).uniq
    %w[encoding-desc.xml bibliography.xml months.xml origPlace.xml findspot.xml teiheader.xsl].each do |name|
      assert File.exist?(Dir.glob(File.join(FIXTURES, "**", name)).first.to_s), "#{name} pinned"
      refute(paths.any? { |path| File.basename(path) == name }, "#{name} is never a document")
    end
  end

  def test_the_chersonesos_oath_reads_line_by_line
    document = parse("urn:nabu:iospe:3.100")
    assert_equal "grc", document.language
    assert_equal "Oath of Chersonesites", document.title
    first = document.first
    assert_equal "urn:nabu:iospe:3.100:1", first.urn
    assert first.text.start_with?("ὀμνύω Δία, Γᾶν, Ἅλιον, Παρθένον,"), first.text
    line4 = document.find { |passage| passage.urn == "urn:nabu:iospe:3.100:4" }
    assert line4.text.end_with?("Χερσονασι"), "Χερσονασι<lb break=\"no\"/>τᾶν — the print-margin rule"
    assert_equal 57, document.count
    refute(document.any? { |passage| passage.urn == "urn:nabu:iospe:3.100:57a" }, "a gap-only line mints nothing")
  end

  def test_the_oath_header_axes_are_mined
    meta = parse("urn:nabu:iospe:3.100").metadata
    assert_equal({ "not_before" => -350, "not_after" => -268, "evidence" => "Палеография",
                   "raw" => "2nd half of IV - early III century B.C.E." }, meta["date"])
    place = meta["place"]
    assert_equal "Chersonesos", place["ancient"]
    assert_equal "226778", place["pleiades"], "origPlace.xml#p003 → Pleiades"
    assert_equal "Sevastopol (Chersonesos)", place["modern"]
    assert_equal "http://www.geonames.org/694423/", place["geonames"], "findspot.xml#sevastopol → GeoNames"
    assert_equal({ "value" => "Oath", "raw" => "document-search.xml#doc24" }, meta.dig("facets", "genre"))
    assert_equal({ "value" => "Stele", "raw" => "monument-search.xml#mon3" }, meta.dig("facets", "object_type"))
    assert_equal({ "value" => "Marble", "raw" => "material-search.xml#m1" }, meta.dig("facets", "material"))
    assert_equal({ "value" => "scalpro" }, meta.dig("facets", "execution"))
    assert_equal ["Irene Polinskaya"], meta["editors"]
    assert_equal "PE3000516", meta["pe"]
  end

  def test_the_latin_building_inscription_keeps_lat
    document = parse("urn:nabu:iospe:1.24")
    assert_equal "lat", document.language
    assert_equal "Building inscription of the Roman garrison", document.title
    assert_match(/\[Imperatori Nervae Tr\]aian\[o Caesari/, document.first.text)
    meta = document.metadata
    assert_equal [114, 117], meta["date"].values_at("not_before", "not_after")
    assert_equal "Tyras", meta.dig("place", "ancient")
    assert_equal "226800", meta.dig("place", "pleiades")
  end

  def test_the_placeholder_date_gives_way_to_the_editors_prose
    meta = parse("urn:nabu:iospe:2.1.1.15").metadata
    assert_equal({ "raw" => "IV century B.C.E.", "evidence" => "Датировка_керамики", "not_before" => -400,
                   "not_after" => -301, "basis" => "prose" }, meta["date"])
    assert_equal "Borysthenes", meta.dig("place", "ancient"), "the seg beside the empty origPlace"
    assert_equal "Berezan", meta.dig("place", "modern")
    assert_nil meta.dig("place", "pleiades"), "Berezan has no authority entry upstream — named only"
    assert_equal "Ownership inscription", meta.dig("facets", "genre", "value")
    assert_equal "Πάρμιος", parse("urn:nabu:iospe:2.1.1.15").first.text
  end

  def test_prose_dates_cover_the_berezan_vocabulary
    read = ->(text) { Nabu::Adapters::IospeEpidocParser.const_get(:ProseDate).read(text) }
    assert_equal [-600, -501], read.call("VI century B.C.E.")
    assert_equal [-550, -501], read.call("2nd half VI century B.C.E.")
    assert_equal [-500, -476], read.call("1st quarter V century B.C.E.")
    assert_equal [-600, -401], read.call("late VI - early V century B.C.E.")
    assert_equal [-525, -500], read.call("ca. 525-500 B.C.E.")
    assert_equal [-550, -550], read.call("ca. 550 BCE")
    assert_equal [nil, -300], read.call("no later than 300 B.C.E.")
    assert_equal [101, nil], read.call("not before II century C.E.")
    assert_equal [801, 1100], read.call("IX-XI century C.E.")
    assert_nil read.call("Archaic period.")
    assert_nil read.call("uncertain date.")
  end

  def test_the_byzantine_block_cites_textpart_lines_and_envelopes_its_dates
    document = parse("urn:nabu:iospe:5.38")
    assert_equal %w[urn:nabu:iospe:5.38:1:1 urn:nabu:iospe:5.38:1:2 urn:nabu:iospe:5.38:2:1], document.map(&:urn)
    assert_equal "Φῶ[ς].", document.first.text
    meta = document.metadata
    assert_equal [301, 700], meta["date"].values_at("not_before", "not_after")
    assert_equal "Demonstrative", meta.dig("facets", "genre", "value"), "two msParts, one value"
    words = document.flat_map { |passage| passage.annotations["words"] || [] }
    assert_includes words, { "form" => "Φῶς", "lemma" => "φῶς" }
  end

  def test_translation_siblings_carry_the_prose_in_three_languages
    english = parse("urn:nabu:iospe:3.100-en", translations: true)
    assert_equal "eng", english.language
    assert_equal "Oath of Chersonesites — English translation", english.title
    assert english.first.text.start_with?("I swear by Zeus, Ge, Helios, Parthenos")
    assert_equal({ "corresp" => "1" }, english.first.annotations)
    russian = parse("urn:nabu:iospe:3.100-ru", translations: true)
    assert_equal "rus", russian.language
    assert_equal 9, russian.count
    assert russian.first.text.start_with?("Клянусь Зевсом")
    ukrainian = parse("urn:nabu:iospe:2.1.1.15-uk", translations: true)
    assert_equal "ukr", ukrainian.language
    assert_equal "[Власність] Парміса.", ukrainian.first.text
    nested = parse("urn:nabu:iospe:5.38-en", translations: true)
    assert_equal ["Light. Alpha, omega.", "Jesus."], nested.map(&:text), "textpart-nested paragraphs"
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "iospe", name: "IOSPE", adapter_class: "Nabu::Adapters::Iospe",
                                        license_class: "attribution")
    load = lambda {
      Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true)
    }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal 12, counts.first, "4 records + 8 translation siblings"
    revisions = catalog[:documents].select_hash(:urn, :revision)
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end
end
