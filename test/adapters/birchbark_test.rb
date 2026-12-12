# frozen_string_literal: true

require "test_helper"
require "digest"
require "tmpdir"

# Birchbark adapter tests: the gramoty.ru birchbark letters as gathered into
# data/birchbark_classes.jsonl (the birchbark-restoration repository), one
# document per letter record. The fixture is thirteen byte-verbatim lines of
# the pinned file (test/fixtures/birchbark/README.md): letters from five
# towns, a joined letter, the lead letter, the Karelian charm, the Latin
# psalm, a genre-less record and one textless pseudo-inscription (the
# rejected grain). Includes the shared AdapterConformance suite.
class BirchbarkTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("birchbark")
  ADAPTER = Nabu::Adapters::Birchbark
  URN = "urn:nabu:birchbark:"

  EXPECTED_URNS = %w[
    novgorod-1029-980 novgorod-109 novgorod-199 novgorod-292 novgorod-488 novgorod-732
    novgorod-9 novgorod-915i novgorod-lead-1 smolensk-2-3 staraya-russa-13 staraya-ryazan-1
  ].map { |slug| "#{URN}#{slug}" }.freeze

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "birchbark"
  end

  def document(slug)
    adapter = ADAPTER.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{slug}" }
    refute_nil ref, "no ref for #{slug}"
    adapter.parse(ref)
  end

  # --- manifest and pin -------------------------------------------------------

  def test_manifest_credits_the_site_and_the_gatherer
    manifest = ADAPTER.manifest
    assert_equal "birchbark", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/Apache License 2\.0/, manifest.license)
    assert_match(/gramoty\.ru/, manifest.credit)
    assert_match(/Институт славяноведения РАН/, manifest.credit)
    assert_match(%r{github\.com/Maximkou1/birchbark-restoration}, manifest.credit)
    assert_equal "https://github.com/Maximkou1/birchbark-restoration", manifest.upstream_url
  end

  def test_the_pin_is_commit_addressed
    assert_equal "678b1e927544f1d12807c6ee41e0d12cb21038ef", ADAPTER::COMMIT
    assert_equal "https://raw.githubusercontent.com/Maximkou1/birchbark-restoration/" \
                 "#{ADAPTER::COMMIT}/data/birchbark_classes.jsonl", ADAPTER::DATA_URL
    assert_equal "99a4528fff996c8b144f1405357e0811f0a50e698ac9e85719a1067b85a6afb6", ADAPTER::DATA_SHA256
  end

  # --- discover: grains -------------------------------------------------------

  def test_discover_mints_one_document_per_letter_record
    assert_equal EXPECTED_URNS.sort, ADAPTER.new.discover(FIXTURES).map(&:id).sort
  end

  def test_a_textless_record_skips_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule, "327 is a pseudo-inscription: [GAP] only"
    assert_equal 0, skips.unrecognized
    assert skips.clean?
    assert(skips.notes.any? { |note| note.start_with?("327: skipped by rule — no legible text") })
  end

  def test_an_unknown_town_prefix_counts_unrecognized
    Dir.mktmpdir do |dir|
      line = File.readlines(File.join(FIXTURES, ADAPTER::FILENAME)).first
      odd = line.sub('"number": "1029/980"', '"number": "Новг. 1"')
      File.write(File.join(dir, ADAPTER::FILENAME), odd)
      adapter = ADAPTER.new
      assert_empty adapter.discover(dir).to_a
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      refute skips.clean?
    end
  end

  def test_a_workdir_without_the_file_yields_nothing
    Dir.mktmpdir { |dir| assert_empty ADAPTER.new.discover(dir).to_a }
  end

  # --- parse ------------------------------------------------------------------

  def test_the_edited_text_is_the_passage_verbatim
    doc = document("novgorod-9")
    assert_equal "orv", doc.language
    assert_equal "Грамота 9", doc.title
    assert_equal 1, doc.size
    passage = doc.first
    assert_equal "#{URN}novgorod-9:1", passage.urn
    assert passage.text.start_with?("+ ѿ гостѧтꙑ къ васильви [е]же ми отьць даѧ[GAP]лъ и роди"),
           "the original field verbatim — brackets and the gatherer's [GAP] marks kept"
  end

  def test_date_band_and_town_ride_the_structured_metadata
    meta = document("staraya-russa-13").metadata
    assert_equal({ "not_before" => 1075, "not_after" => 1100,
                   "raw" => "1075‒1100 (с вероятным смещением назад)" }, meta.fetch("date"))
    assert_equal "Старая Русса", meta.fetch("place")
    assert_equal "Ст. Р. 13", meta.fetch("number")
    assert_equal "Грамота Ст. Р. 13", document("staraya-russa-13").title
  end

  def test_category_and_genre_ride_verbatim_and_the_genre_facet_lists_every_label
    meta = document("novgorod-199").metadata
    assert_equal "учебные тексты", meta.fetch("category")
    assert_equal "азбука // склады // частное письмо // подпись к рисунку", meta.fetch("genre")
    assert_equal({ "value" => "азбука | склады | частное письмо | подпись к рисунку" },
                 meta.fetch("facets").fetch("genre"))
  end

  def test_a_genre_less_record_falls_back_to_its_category
    meta = document("novgorod-732").metadata
    assert_equal "-", meta.fetch("genre")
    assert_equal({ "value" => "письма" }, meta.fetch("facets").fetch("genre"))
  end

  def test_joined_lead_and_icon_numbers_slug_stably
    assert_equal "Грамота 1029/980", document("novgorod-1029-980").title
    assert_equal "Грамота 915-И", document("novgorod-915i").title
    lead = document("novgorod-lead-1")
    assert_equal "Грамота Свинц. 1", lead.title
    assert_equal "Новгород", lead.metadata.fetch("place")
    assert_equal "Смоленск", document("smolensk-2-3").metadata.fetch("place")
  end

  def test_the_non_slavic_records_carry_their_own_languages
    { "novgorod-292" => "krl", "novgorod-488" => "lat" }.each do |slug, language|
      doc = document(slug)
      assert_equal language, doc.language, slug
      assert_equal [language], doc.map(&:language), slug
    end
  end

  # The find town projects as the findspot facet (config/facet_map.yml) and
  # the orv-birchbark-novgorod rule stages the East Slavic letters of the
  # Novgorod land (Novgorod, Staraya Russa, Torzhok) onto Old Novgorodian.
  # Letters from other towns stay bare orv; the letters in other languages
  # (krl, lat here) are never touched — the rule reads orv documents only.
  def test_the_novgorod_land_letters_stage_onto_old_novgorodian
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    source = catalog[:sources].insert(slug: "birchbark", name: "Birchbark", adapter_class: ADAPTER.name,
                                      license_class: "attribution")
    adapter = ADAPTER.new
    adapter.discover(FIXTURES).each do |ref|
      doc = adapter.parse(ref)
      catalog[:documents].insert(source_id: source, urn: doc.urn, language: doc.language,
                                 content_sha256: "x", metadata_json: JSON.generate(doc.metadata))
    end
    facet_map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    Nabu::Store::FacetBuilder.refresh_source!(catalog: catalog, slug: "birchbark", facet_map: facet_map)
    rules = Nabu::LectRules.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_facet_rules.yml"))
    rule = rules.find("orv-birchbark-novgorod") || flunk("the shipped rules file must carry the rule")
    assert_equal %w[birchbark orv findspot], [*rule.sources, rule.code, rule.facet]
    journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
    Nabu::Store::LectJournal.migrate!(journal)
    rules.apply!(rule, catalog: catalog, journal: journal)
    assigned = journal[:lect_assignments].select_hash(:urn, :lect_id)
    novgorod_land = %w[novgorod-1029-980 novgorod-109 novgorod-199 novgorod-732 novgorod-9
                       novgorod-915i novgorod-lead-1 staraya-russa-13]
    assert_equal novgorod_land.to_h { |slug| ["#{URN}#{slug}", "orv/novg"] }, assigned,
                 "Smolensk and Staraya Ryazan stay bare orv; the Karelian and Latin letters are untouched"
  ensure
    journal&.disconnect
    catalog&.disconnect
  end

  def test_derived_and_model_fields_never_ride
    meta = document("novgorod-109").metadata
    %w[target masked date_target category_mapped date_interval].each do |key|
      refute meta.key?(key), "#{key} is the gatherer's derived layer"
    end
  end

  # --- fetch ------------------------------------------------------------------

  def test_fetch_lands_the_file_and_verifies_the_pin
    body = File.binread(File.join(FIXTURES, ADAPTER::FILENAME))
    stub_request(:get, ADAPTER::DATA_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(data_sha256: Digest::SHA256.hexdigest(body)).fetch(dir)
      assert_equal body, File.binread(File.join(dir, ADAPTER::FILENAME))
      refute_nil report.sha
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    body = File.binread(File.join(FIXTURES, ADAPTER::FILENAME))
    stub_request(:get, ADAPTER::DATA_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new(data_sha256: "0" * 64).fetch(dir) }
      assert_match(/re-pin/, error.message)
      refute File.exist?(File.join(dir, ADAPTER::FILENAME))
    end
  end
end
