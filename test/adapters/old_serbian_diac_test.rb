# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# OldSerbianDiac adapter tests: UD_Old_Serbian-DiaC (Vladimir Polomac,
# Zenodo 19317842, CC BY 4.0) — the eight oldest Old Serbian charters,
# hand-lemmatized and morphologically annotated, one CoNLL-U file. The
# fixture keeps real blocks of five charters (README): the charter grain,
# the bare `# newdoc` paragraph markers that must not open a document,
# the heading dates (a day, a year span) and recipients. No network:
# fetch runs against a WebMock stub of the real Zenodo URL.
class OldSerbianDiacTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("old-serbian-diac")
  URL = "https://zenodo.org/records/19317842/files/UD_Old_Serbian-DiaC.conllu"
  PREFIX = "urn:nabu:old-serbian-diac:"

  def conformance_adapter = Nabu::Adapters::OldSerbianDiac.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "old-serbian-diac"

  # --- manifest ---------------------------------------------------------------

  def test_manifest_quotes_the_record_licence
    manifest = Nabu::Adapters::OldSerbianDiac.manifest
    assert_equal "old-serbian-diac", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/Creative Commons Attribution 4\.0 International/, manifest.license)
    assert_match(/Polomac/, manifest.license, "the credit travels with the grant")
    assert_equal "https://zenodo.org/records/19317842", manifest.upstream_url
    assert_equal "conllu", manifest.parser_family
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_numbered_charter_and_never_splits_on_a_bare_newdoc
    refs = conformance_adapter.discover(FIXTURES).to_a
    assert_equal %w[1 2 3 4 7].map { "#{PREFIX}#{_1}" }, refs.map(&:id),
                 "the bare `# newdoc` lines inside charters 2 and 4 are paragraph markers"
    assert_equal "Повеља бана Кулина Дубровнику (29. VIII 1189)", refs[1].metadata["heading"]
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
  end

  # --- parse ------------------------------------------------------------------

  def test_a_charter_holds_its_own_sentences_cited_by_number
    document = parse("2")
    assert_equal "srp", document.language
    assert_equal "Повеља бана Кулина Дубровнику (29. VIII 1189)", document.title
    assert_equal %w[1 2 3].map { "#{PREFIX}2:#{_1}" }, document.map(&:urn),
                 "the paragraph markers inside the charter split nothing"
    assert_equal "† ꙋ име ѡца и сн҃а : и ст҃ога дх҃а", document.first.text
  end

  def test_the_one_sentence_charter_parses
    document = parse("3")
    assert_equal ["#{PREFIX}3:1"], document.map(&:urn)
    assert_equal "крьст кнеза миросьлава ·:·", document.first.text
  end

  def test_tokens_carry_the_hand_made_lemma_and_morphology
    token = parse("1").first.annotations.fetch("tokens")[1]
    assert_equal "ѣзь", token["form"]
    assert_equal "јаз", token["lemma"], "the edition's lemma, in modern Serbian Cyrillic"
    assert_equal "PRON", token["upos"]
    assert_equal "Case=Nom|Number=Sing|Person=1|PronType=Prs", token["feats"]
  end

  def test_the_private_use_glyph_rides_verbatim
    assert_includes parse("4").first.text, "\u{E003}", "canonical means canonical"
  end

  # --- dates and recipients ---------------------------------------------------

  def test_heading_dates_are_mined_as_the_charters_own_envelope
    assert_equal({ "not_before" => 1186, "not_after" => 1186, "raw" => "27. IX 1186" }, parse("1").metadata["date"])
    assert_equal({ "not_before" => 1198, "not_after" => 1199, "raw" => "1198-1199" }, parse("4").metadata["date"])
    assert_equal({ "not_before" => 1234, "not_after" => 1234, "raw" => "4. II 1234" }, parse("7").metadata["date"])
  end

  def test_the_recipient_rides_metadata_and_no_place_is_claimed
    assert_equal "Dubrovnik", parse("2").metadata["recipient"]
    assert_equal "Hilandar monastery", parse("4").metadata["recipient"]
    refute parse("4").metadata.key?("place"), "the headings name the recipient, never the place of issue"
  end

  def test_heading_date_reads_only_the_closing_parenthetical
    assert_nil Nabu::Adapters::OldSerbianDiac.heading_date("Повеља без датума")
    assert_equal 1214, Nabu::Adapters::OldSerbianDiac.heading_date("Повеља (1214-1235)")["not_before"]
  end

  # --- damage is loud -----------------------------------------------------------

  def test_a_sentence_filed_under_another_charter_raises
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "UD_Old_Serbian-DiaC.conllu"),
                 "# newdoc id = \u21161. Повеља (1200)\n# sent_id = \u21162/1\n# text = и\n" \
                 "1\tи\tи\tCCONJ\t_\t_\t_\t_\t_\t_\n\n")
      adapter = conformance_adapter
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
      assert_match(/not in charter 1/, error.message)
    end
  end

  # --- fetch (WebMock only) ---------------------------------------------------

  def test_fetch_downloads_the_record_file
    stub_request(:get, URL).to_return(status: 200,
                                      body: File.binread(File.join(FIXTURES, "UD_Old_Serbian-DiaC.conllu")))
    Dir.mktmpdir do |workdir|
      report = conformance_adapter.fetch(workdir)
      assert_match(/\A\h{64}\z/, report.sha)
      assert_equal 5, conformance_adapter.discover(workdir).count
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, URL).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { conformance_adapter.fetch(workdir) } }
  end

  def test_probe_heads_the_record_file
    assert_equal :http_zip, Nabu::Adapters::OldSerbianDiac.remote_probe_strategy
    assert_equal [URL], Nabu::Adapters::OldSerbianDiac.http_probe_targets.map(&:zip_url)
  end

  # --- store ------------------------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "old-serbian-diac", name: "UD_Old_Serbian-DiaC",
                                        adapter_class: "Nabu::Adapters::OldSerbianDiac",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                                full: true)
    assert_equal 5, first.added
    assert_equal 0, first.errored
    assert_equal 10, catalog[:passages].count

    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                                 full: true)
    assert_equal 0, second.errored
    assert_equal 5, second.skipped
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  def test_registry_resolves_the_source_unwired
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["old-serbian-diac"]
    refute_nil entry
    assert_equal Nabu::Adapters::OldSerbianDiac, entry.adapter_class
    refute entry.wired, "wired: false until the first real sync is verified"
    assert_equal Nabu::Adapters::OldSerbianDiac.manifest, entry.manifest
  end

  private

  def parse(number)
    adapter = conformance_adapter
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == "#{PREFIX}#{number}" })
  end
end
