# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# The Kyprianos adapter: the Würzburg database of ancient ritual texts and
# objects, two pinned CSV exports (Manuscripts, Texts exports) of 24 July
# 2026. Fixtures are whole records cut byte-verbatim from the downloads
# (test/fixtures/kyprianos/README.md), plus the rejected subset Texts table
# as its grain specimen. Fetch runs against WebMock stubs with the pins
# overridden.
class KyprianosTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("kyprianos"), "release")
  URN = "urn:nabu:kyprianos"
  UPLOADS = "https://www.coptic-magic.phil.uni-wuerzburg.de/wp-content/uploads/2026/07"
  MS_URL = "#{UPLOADS}/Kyprianos_Manuscripts_24.07.2026.csv".freeze
  TEXTS_URL = "#{UPLOADS}/Kyprianos_Texts_exports_24.07.2026.csv".freeze
  TEXTS = %w[t32 t45 t55 t254 t344 t1505 t6970].freeze
  CATALOGUE = %w[m491 m2106 m2254 m3801].freeze

  def conformance_adapter
    Nabu::Adapters::Kyprianos.new(translations: true)
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "kyprianos"
  end

  # Catalogue manuscripts and editorial-only texts carry no passage by design.
  def conformance_metadata_only?(document)
    document.metadata["text_layer"] == "none"
  end

  # --- manifest ------------------------------------------------------------------

  def test_manifest_quotes_the_usage_policy
    manifest = Nabu::Adapters::Kyprianos.manifest
    assert_equal "kyprianos", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "The Kyprianos Database is made available under the Open Database License: " \
                                      "http://opendatacommons.org/licenses/odbl/1.0/"
    assert_includes manifest.license, "Database Contents License: http://opendatacommons.org/licenses/dbcl/1.0/"
  end

  def test_the_pins_are_the_two_exports
    files = Nabu::Adapters::Kyprianos::FILES
    assert_equal MS_URL, files.dig("manuscripts", :url)
    assert_equal TEXTS_URL, files.dig("texts", :url)
    assert_equal "5c494654afc3c2900ff37e7bf85570960a0a8a64d02811297c69851b2c8c5996", files.dig("manuscripts", :sha256)
    assert_equal "727b7ecefdc90e6d63df73163ffada571992e6c98234b0053e3ddc8a1cafc1c2", files.dig("texts", :sha256)
  end

  # --- discover: grains ----------------------------------------------------------

  def test_discover_mints_texts_their_siblings_and_the_text_less_manuscripts
    ids = conformance_adapter.discover(FIXTURES).map(&:id)
    siblings = %w[t32 t45 t55 t344 t1505 t6970].map { |t| "#{t}-en" }
    expected = TEXTS.flat_map { |t| [t, *("#{t}-en" if siblings.include?("#{t}-en"))] } + CATALOGUE
    assert_equal expected.map { |id| "#{URN}:#{id}" }, ids
  end

  def test_without_translations_no_sibling_is_minted
    ids = Nabu::Adapters::Kyprianos.new.discover(FIXTURES).map(&:id)
    assert_empty ids.grep(/-en\z/)
    refute_includes ids, "#{URN}:m44", "a manuscript a text cites is never a document of its own"
  end

  def test_the_subset_texts_table_is_skipped_by_rule_and_strays_are_unrecognized
    skips = conformance_adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/Kyprianos_Texts_24\.07\.2026\.csv: another dated Kyprianos export/, skips.notes.first)
    with_copy do |dir|
      File.write(File.join(dir, "stray.txt"), "x")
      assert_equal 1, conformance_adapter.discovery_skips(dir).unrecognized
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
  end

  # --- the text: numbered lines ---------------------------------------------------

  def test_one_passage_per_numbered_line_with_the_page_heading_kept
    document = parse("t45")
    assert_equal "cop", document.language
    assert_equal "Silencing the husband of a woman", document.title
    assert_equal (1..5).map { |n| "#{URN}:t45:#{n}" }, document.map(&:urn)
    first = document.first
    assert_equal "ⲟⲩⲕⲁⲣⲱⲃ ⲉⲡϩⲁⲓ ⲛⲟⲩⲥϩⲓⲙⲉ ϭⲁⲡ ⲡⲱⲃ", first.text
    assert_equal({ "line" => "1", "preceding" => ["p. 2"] }, first.annotations)
  end

  def test_a_repeated_line_label_opens_the_next_block
    assert_equal %w[21 22 b2:22].map { |tail| "#{URN}:t55:#{tail}" }, urns("t55")
    back = parse("t344").find { |p| p.urn == "#{URN}:t344:b2:1" }
    assert_equal ["Back"], back.annotations["preceding"]
    assert_equal 23, parse("t344").count
  end

  def test_the_greek_line_and_running_count_numbering
    document = parse("t1505")
    assert_equal "grc", document.language
    assert_equal ["#{URN}:t1505:9", "#{URN}:t1505:10"], document.map(&:urn)
    assert_equal "τῷ δεσπότῃ μου     Ψάιτι", document.first.text, "spacing inside a line stays upstream's"
    assert_equal "51", document.first.annotations["running"]
    assert_equal ["˟"], document.passages.last.annotations["preceding"]
  end

  def test_an_unnumbered_text_is_one_whole_text_passage
    document = parse("t6970")
    assert_equal ["#{URN}:t6970:all"], document.map(&:urn)
    assert document.metadata["unnumbered"]
  end

  def test_an_editorial_only_text_is_metadata_only
    document = parse("t254")
    assert_empty document
    assert_equal "none", document.metadata["text_layer"]
    assert_equal "[no linguistic content]", document.metadata["editorial_note"]
    assert_equal "zxx", document.language
  end

  # --- the -en translation sibling ----------------------------------------------------

  def test_the_translation_is_cut_at_its_line_markers
    document = parse("t45-en")
    assert_equal "eng", document.language
    assert_equal "translation", document.metadata["kind"]
    assert_equal (1..4).map { |n| "#{URN}:t45-en:#{n}" }, document.map(&:urn)
    assert_equal "A silencing of the husband of a woman: Take the hair", document.first.text
  end

  def test_the_translation_tails_follow_the_block_rule_and_merge_a_doubled_marker
    tails = urns("t344-en").map { |urn| urn.delete_prefix("#{URN}:t344-en:") }
    assert_equal ["head", *(1..11).map(&:to_s), *(1..11).map { |n| "b2:#{n}" }], tails
    eleven = parse("t344-en").find { |p| p.urn.end_with?("-en:11") }
    assert_equal "writes with his ⟨own⟩ hand. Back", eleven.text
  end

  def test_a_translation_without_markers_is_one_passage
    assert_equal ["#{URN}:t6970-en:all"], urns("t6970-en")
  end

  # --- mined axes ----------------------------------------------------------------------

  def test_a_text_carries_its_copy_dates_and_its_manuscripts_place_and_numbers
    metadata = parse("t32").metadata
    assert_equal({ "not_before" => 651, "not_after" => 800, "raw" => "651 to 800" }, metadata["date"])
    assert_equal({ "ancient" => "Arsinoites (Fayum), Egypt (?)", "ref" => "tm:332" }, metadata["place"])
    assert_equal "100001", metadata["tm_nr"]
    assert_equal "KYP T32", metadata["kyp_id"]
    assert_equal "KYP M84", metadata["manuscript"]
    assert_equal "http://data.copticscriptorium.org/texts/magicalpapyri/curse-to-undo-sinews/",
                 metadata["coptic_scriptorium"]
    assert_equal "https://www.coptic-magic.phil.uni-wuerzburg.de/index.php/text/kyp-t-32/", metadata["upstream_page"]
    assert_equal({ "value" => "Sahidic with Fayumic features" }, metadata.dig("facets", "dialect"))
  end

  def test_the_category_heads_are_the_genre_facet_and_fold_in_the_kind_map
    assert_equal "Magical | Documentary", parse("t1505").metadata.dig("facets", "genre", "value")
    assert_equal "Magical | Incantation Bowl", parse("m3801").metadata.dig("facets", "genre", "value")
    map = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__)).dig("sources", "kyprianos")
    assert_equal "genre", map["facet"]
    assert_equal "magic/incantation", map.dig("map", "Incantation Bowl")
  end

  def test_a_catalogue_manuscript_is_metadata_only_with_its_axes
    document = parse("m2254")
    assert_empty document
    assert_equal "grc", document.language
    assert_equal "Inv. MAH 20151", document.title
    assert_equal({ "not_before" => -100, "not_after" => 200, "raw" => "-100 to 200" }, document.metadata["date"])
    assert_equal({ "ancient" => "Asia Minor" }, document.metadata["place"], "no TM place id, no ref")
    assert_equal %w[100009 105794], parse("m491").metadata["tm_nrs"]
    assert_nil parse("m2106").metadata["date"], "the undated manuscript mints no date"
    assert_equal "arc", parse("m3801").language
  end

  def test_the_dialect_rule_maps_sahidic_onto_the_registry
    rules = YAML.safe_load_file(File.expand_path("../../config/lect_facet_rules.yml", __dir__))["rules"]
    rule = rules.find { |r| r["id"] == "kyprianos-dialect" }
    assert_equal ["kyprianos"], rule["sources"]
    assert_equal "cop/sah", rule.dig("map", "Sahidic")
    assert_equal "Sahidic", parse("t45").metadata.dig("facets", "dialect", "value")
  end

  def test_idempotent_two_parses_are_identical
    view = ->(document) { [document.metadata, document.map { |p| [p.urn, p.text, p.annotations] }] }
    assert_equal view.call(parse("t344")), view.call(parse("t344"))
  end

  def test_a_dropped_column_is_a_parse_error
    with_copy do |dir|
      path = File.join(dir, "texts", "Kyprianos_Texts_exports_24.07.2026.csv")
      File.binwrite(path, File.binread(path).sub('"translation"', '"rendering"'))
      adapter = Nabu::Adapters::Kyprianos.new
      assert_raises(Nabu::ParseError) { adapter.discover(dir).to_a }
    end
  end

  # --- store: idempotent double-load ------------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "kyprianos", name: "Kyprianos",
                                        adapter_class: "Nabu::Adapters::Kyprianos", license_class: "attribution")
    adapter = conformance_adapter
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 17, first.added
    assert_equal 0, first.errored
    passages = catalog[:passages].count
    assert_equal 43 + 42, passages, "43 edition lines + 42 translation segments"
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 17, second.skipped, "a byte-identical reload skips every document"
    assert_equal passages, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry ---------------------------------------------------------------------------

  def test_registry_resolves_kyprianos_unwired_and_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["kyprianos"]
    refute_nil entry, "kyprianos must be registered in config/sources/"
    assert_equal Nabu::Adapters::Kyprianos, entry.adapter_class
    assert_equal "manual", entry.sync_policy
    refute entry.wired, "wired only after the first real sync is verified"
    assert entry.translations
  end

  # --- fetch ------------------------------------------------------------------------------

  def test_fetch_downloads_both_files_and_verifies_the_pins
    bodies = stub_both
    Dir.mktmpdir do |dir|
      adapter = Nabu::Adapters::Kyprianos.new(translations: true, pins: bodies.transform_values { |b| sha(b) })
      report = adapter.fetch(dir)
      assert_equal sha(bodies["texts"]), report.sha
      assert File.file?(File.join(dir, "texts", "Kyprianos_Texts_exports_24.07.2026.csv"))
      assert_equal 17, adapter.discover(dir).count
      assert_equal 0, adapter.discovery_skips(dir).unrecognized, "the fetch state files are not grains"
    end
  end

  def test_fetch_rejects_a_sha_drift_loudly
    stub_both
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Kyprianos.new.fetch(dir) }
      assert_match(/pin/, error.message)
      assert_empty Dir.glob("**/*.csv", base: dir), "a failed pin never writes a table"
    end
  end

  private

  def parse(id)
    adapter = conformance_adapter
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == "#{URN}:#{id}" })
  end

  def urns(id) = parse(id).map(&:urn)

  def sha(body) = Digest::SHA256.hexdigest(body)

  def stub_both
    bodies = {
      "manuscripts" => File.binread(File.join(FIXTURES, "manuscripts", "Kyprianos_Manuscripts_24.07.2026.csv")),
      "texts" => File.binread(File.join(FIXTURES, "texts", "Kyprianos_Texts_exports_24.07.2026.csv"))
    }
    stub_request(:get, MS_URL).to_return(status: 200, body: bodies["manuscripts"])
    stub_request(:get, TEXTS_URL).to_return(status: 200, body: bodies["texts"])
    bodies
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end
end
