# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# CoptOT — the Göttingen Academy's Coptic Old Testament manuscript room.
# Fixture ground truth (retrieved 2027-01-01, test/fixtures/coptot/README.md):
# liste.xml is the real Liste answer trimmed to 24 records (count="1680"
# kept verbatim); transcripts/ holds three real transcript/get answers
# trimmed at a page boundary (620006 sa 6 — Psalms, Sahidic; 610002 pbo 2
# — Genesis, Bohairic; 633201 ac 201 — Hosea, Akhmimic) and two rejected-
# grain specimens whole: 608001 (Boe 1's "No Transcription Available" error
# answer) and 1820025 (the room's Ethiopic base text, a non-manuscript
# record).
class CoptotTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance
  include PacedCrawlUnservedWiring

  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:transcript_path, dir, id) }]
  end

  SLUG = "coptot"
  ADAPTER = Nabu::Adapters::Coptot
  FIXTURES = File.expand_path("../fixtures/coptot", __dir__)
  URN = "urn:nabu:coptot:"
  API = "https://coptot.manuscriptroom.com/community/vmr/api"
  NO_TRANSCRIPT_BODY = '<error code="1" message="No Transcription Available for GA: Boe 1 page: ALL"/>'

  def conformance_adapter = adapter
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = SLUG

  def adapter(**knobs) = ADAPTER.new(delay: 0, sleeper: ->(_seconds) {}, **knobs)

  def document(slug)
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{slug}" }
    refute_nil ref, "no ref for #{slug}"
    adapter.parse(ref)
  end

  # --- manifest + declarations -----------------------------------------------

  def test_manifest_is_cc_by_sa_attribution_and_credits_the_academy
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(%r{Attribution-ShareAlike 4\.0.*creativecommons\.org/licenses/by-sa/4\.0}, manifest.license)
    assert_includes manifest.credit, "Niedersächsische Akademie der Wissenschaften zu Göttingen"
    assert_equal "coptot-tei", manifest.parser_family
  end

  def test_the_lane_is_live_paced_and_priced
    spec = ADAPTER::TRANSCRIPT_CRAWL
    refute spec.schedule.suspended?
    assert_in_delta 1.0, spec.delay, 0.001
    assert_operator spec.answer_seconds, :>, 0, "a read never sliced is priced items × (delay + answer)"
    assert_equal %w[denied not-found malformed no-transcript textless timeout-stuck server-error], spec.class_names
    assert_equal [spec.schedule], Nabu::PacedCrawl.schedules_of(ADAPTER)
  end

  # --- census ----------------------------------------------------------------

  def test_the_census_splits_the_crawl_universe_from_the_rejected_records
    census = adapter.census(FIXTURES)
    assert_equal 1680, census[:count], "upstream's own advertised total rides verbatim"
    assert_equal 24, census[:records].size
    assert_equal 18, census[:in_scope].size
    assert_equal %w[629000 1620025 1820025 9994468 9994485 10508209], census[:rejected].map(&:doc_id)
    assert_equal %w[base-text base-text], census[:rejected].select { |r| r.rule == "base-text" }.map(&:rule)
    assert_equal %w[88004 92002 536575], census[:in_scope].first(3).map(&:doc_id), "Liste order is crawl order"
  end

  def test_sigla_slug_and_uncatalogued_fragments_take_their_doc_id
    assert_equal "sa-6", ADAPTER.siglum_slug("sa 6", "620006")
    assert_equal "bo-3000l", ADAPTER.siglum_slug("bo 3000L", "613000")
    assert_equal "monb-ba", ADAPTER.siglum_slug("MONB.BA", "690001")
    assert_equal "wolfenbuttel", ADAPTER.siglum_slug("Wolfenbüttel", "990100")
    assert_equal "uncat-9910010",
                 ADAPTER.siglum_slug("Uncat - Paris, Bibliothèque nationale de France, Copte 129(1)", "9910010")
  end

  def test_the_list_date_reads_into_an_envelope
    cases = {
      "VI/VII" => [501, 700], "VII-VIII" => [601, 800], "IV" => [301, 400], "VIII?" => [701, 800],
      "XII(?)" => [1101, 1200], "XIa" => [1001, 1100], "Ⲭ/ⲬⲒ" => [901, 1100], "ⲒⲬ" => [801, 900],
      "848" => [848, 848], "1273 AD" => [1273, 1273], "1777 A.D." => [1777, 1777], "982/992" => [982, 992],
      "892/3" => [892, 893], "992 or 982" => [982, 992], "927/928-939/940" => [927, 940],
      "c. 650-750" => [650, 750], "13th/14th century" => [1201, 1400], "16th century" => [1501, 1600],
      "1118 AD (834 AM)" => [1118, 1118], "XII/XIII; after Patriarchal Reform" => [1101, 1300],
      "IX–XI (Elanskaja)" => [801, 1100], "IX/X; before Patriarchal Reform" => [801, 1000]
    }
    cases.each do |raw, bounds|
      date = ADAPTER.date_for(raw)
      refute_nil date, raw
      assert_equal bounds, [date["not_before"], date["not_after"]], raw
      assert_equal raw, date["raw"]
    end
    ["", "Before 1443 AD; after Patriarchal Reform", "Before 1131 AD and Patriarchal Reform", "IIX-XI"].each do |raw|
      assert_nil ADAPTER.date_for(raw), "#{raw.inspect}: no honest envelope"
    end
  end

  # --- discover --------------------------------------------------------------

  def test_discover_yields_the_coptic_transcriptions_and_skips_the_rejected_grains_by_rule
    refs = adapter.discover(FIXTURES).to_a
    assert_equal %W[#{URN}pbo-2 #{URN}sa-6 #{URN}ac-201], refs.map(&:id)
    assert_equal({ "doc_id" => "610002", "siglum" => "pbo 2" }, refs.first.metadata)
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.match?(%r{transcripts/608001\.xml: an upstream error answer .* skipped by rule}) })
    assert(skips.notes.any? { |n| n.match?(%r{transcripts/1820025\.xml: .*base text.* skipped by rule}) })
  end

  def test_a_non_coptic_transcription_and_strays_are_counted_never_dropped
    staged do |dir|
      path = File.join(dir, "transcripts", "92002.xml")
      FileUtils.cp(File.join(dir, "transcripts", "620006.xml"), path)
      File.write(path, File.read(path).sub('<language ident="sa">', '<language ident="grc">'))
      FileUtils.cp(File.join(dir, "transcripts", "620006.xml"), File.join(dir, "transcripts", "34000.xml"))
      File.write(File.join(dir, "notes.txt"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 3, skips.skipped_by_rule
      assert_equal 2, skips.unrecognized
      assert(skips.notes.any? { |n| n.include?("92002.xml") && n.include?("language grc") })
      assert(skips.notes.any? { |n| n.include?("34000.xml") && n.include?("not in the held Liste") })
      assert_equal 3, adapter.discover(dir).count
    end
  end

  def test_colliding_sigla_take_a_doc_id_suffix
    staged do |dir|
      %w[608302 6083002].each do |id|
        FileUtils.cp(File.join(dir, "transcripts", "620006.xml"), File.join(dir, "transcripts", "#{id}.xml"))
      end
      ids = adapter.discover(dir).map(&:id)
      assert_includes ids, "#{URN}boe-302-d608302"
      assert_includes ids, "#{URN}boe-302-d6083002"
    end
  end

  def test_an_empty_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_empty adapter.census(dir)[:records]
    end
  end

  # --- parse -----------------------------------------------------------------

  def test_sa6_parses_one_passage_per_psalm_verse
    doc = document("sa-6")
    assert_equal "cop", doc.language
    assert_equal "sa 6 (Dublin, Chester Beatty Library, Ms. C (Copt. Ms. 815))", doc.title
    assert_equal (1..6).map { |v| "#{URN}sa-6:ps.1.#{v}" }, doc.map(&:urn)
    assert doc.first.text.start_with?("ⲛⲁⲓ̈ⲁⲧ︤ϥ︥ ⲙ̄ⲡⲣⲱⲙⲉ ⲉⲧⲉⲙ̄ⲡϥⲃⲱⲕ")
    assert_equal "PSA 1.1", doc.first.annotations["tokens"].first["citation_part"]
  end

  def test_metadata_mines_the_list_and_the_header
    meta = document("sa-6").metadata
    assert_equal "Sahidic", meta["dialect"]
    assert_equal({ "values" => ["Sahidic"] }, meta.dig("facets", "dialect"))
    assert_equal({ "not_before" => 501, "not_after" => 700, "raw" => "VI/VII" }, meta["date"])
    assert_equal [{ "country" => "Ireland", "settlement" => "Dublin", "repository" => "Chester Beatty Library",
                    "idno" => "Ms. C (Copt. Ms. 815)" }], meta["holdings"]
    refute meta.key?("place"), "the holding library is not an origin claim"
    assert_equal "https://creativecommons.org/licenses/by-sa/4.0/", meta["license_url"]
    assert_equal "Transcribers: Chrysi Kotsifou; Revisors: Leila Hyde", meta["credits"]
    assert_equal "https://coptot.manuscriptroom.com/manuscript-workspace?docID=620006", meta["permalink"]
    assert_equal %w[ps], meta["books"]
  end

  def test_the_dialects_of_the_header_reach_the_facet
    assert_equal "Bohairic", document("pbo-2").metadata["dialect"]
    assert_equal({ "not_before" => 301, "not_after" => 400, "raw" => "IV" }, document("pbo-2").metadata["date"])
    akhmimic = document("ac-201")
    assert_equal "Akhmimic", akhmimic.metadata["dialect"]
    assert_equal %w[Paris Vienna], akhmimic.metadata["holdings"].map { |h| h["settlement"] },
                 "every msIdentifier the header lists, not only the first"
    assert_equal "#{URN}ac-201:hos.1.1", akhmimic.first.urn
  end

  def test_a_transcript_without_the_cc_statement_is_not_admitted
    staged do |dir|
      path = File.join(dir, "transcripts", "620006.xml")
      File.write(path, File.read(path).sub("creativecommons.org/licenses/by-sa/4.0/", "example.org/terms"))
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}sa-6" }
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/no Creative Commons statement/, error.message)
    end
  end

  # --- fetch (WebMock, no network) -------------------------------------------

  def test_the_crawl_list_hook_fetches_the_liste_once
    Dir.mktmpdir do |dir|
      liste = stub_liste
      crawler = adapter
      assert Nabu::PacedCrawl.seeds_census?(crawler)
      assert_match(/\Acensus 24 Liste record\(s\).* — Liste fetched\z/, crawler.ensure_crawl_census!(dir))
      assert_nil crawler.ensure_crawl_census!(dir), "a held list is not fetched again"
      assert_requested liste, times: 1
      refute Dir.exist?(File.join(dir, "transcripts"))
    end
  end

  def test_fetch_censuses_then_crawls_one_slice_and_ledgers_the_classes
    Dir.mktmpdir do |dir|
      stub_liste
      stub_transcript("88004", NO_TRANSCRIPT_BODY)
      stub_transcript("92002", '<error code="300" message="docID: 92002 not found"/>')
      stub_transcript("536575", File.read(File.join(FIXTURES, "transcripts", "620006.xml")))
      lane = adapter(slice: 3, clock: -> { Time.utc(2027, 1, 1) })
      report = lane.fetch(dir)
      assert File.file?(File.join(dir, "transcripts", "536575.xml"))
      ledger = JSON.parse(File.read(File.join(dir, ".coptot-crawl.json")))
      assert_equal %w[88004], ledger["no-transcript"]
      assert_equal %w[92002], ledger["not-found"]
      state = JSON.parse(File.read(File.join(dir, ".coptot-census.json")))
      assert_equal({ "url" => "#{API}/metadata/liste/get/", "fetched_on" => "2027-01-01", "count" => 24 },
                   state.slice("url", "fetched_on", "count"))
      assert_match(/census 24 Liste record\(s\) \(upstream count 24\) = 18 to crawl \+ 6 rejected by rule/,
                   report.notes)
      assert_equal ["#{URN}mich-an"], lane.discover(dir).map(&:id)
    end
  end

  def test_a_truncated_liste_aborts_before_it_lands
    Dir.mktmpdir do |dir|
      stub_request(:get, "#{API}/metadata/liste/get/")
        .to_return(status: 200, body: File.read(File.join(FIXTURES, "liste.xml")))
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/TRUNCATED/, error.message)
      refute File.exist?(File.join(dir, "liste.xml"))
    end
  end

  def test_requests_carry_the_library_user_agent
    Dir.mktmpdir do |dir|
      stub_liste
      adapter.ensure_crawl_census!(dir)
      assert_requested(:get, "#{API}/metadata/liste/get/",
                       headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT })
    end
  end

  def test_transcript_answers_classify_into_the_ledger_classes
    tei = File.read(File.join(FIXTURES, "transcripts", "633201.xml"))
    assert_equal [:ok, nil], ADAPTER.transcript_verdict(tei)
    assert_equal [:empty, nil], ADAPTER.transcript_verdict(NO_TRANSCRIPT_BODY)
    assert_equal [:denied, "not-found"], ADAPTER.transcript_verdict('<error code="300" message="docID: 1 not found"/>')
    assert_equal [:denied, "malformed"], ADAPTER.transcript_verdict("<html><body>Service unavailable</body></html>")
    assert_equal [:empty, "textless"], ADAPTER.transcript_verdict(tei.gsub(%r{<ab\b.*?</ab>}m, ""))
  end

  def test_http_429_is_a_clean_stop
    Dir.mktmpdir do |dir|
      stub_request(:get, "#{API}/transcript/get/?docID=88004&pageID=ALL&format=teiraw")
        .to_return(status: 429, body: "Too Many Requests")
      assert adapter.send(:fetch_transcript!, dir, "88004").halt?
      refute File.exist?(File.join(dir, "transcripts", "88004.xml"))
    end
  end

  def test_an_upstream_outage_aborts_the_slice_unledgered
    Dir.mktmpdir do |dir|
      stub_liste
      stub_request(:get, %r{#{Regexp.escape(API)}/transcript/get/}).to_return(status: 503, body: "down")
      error = assert_raises(Nabu::FetchError) { adapter(slice: 5, timeout_backoff: 0).fetch(dir) }
      assert_match(/upstream outage/, error.message)
    end
  end

  # --- idempotency + registry ------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "CoptOT", adapter_class: "Nabu::Adapters::Coptot",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 3, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal [3, 41], counts
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_coptot_unwired_and_deferred
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    refute entry.wired, "unwired until the first crawl is loaded and verified"
    assert entry.index_deferred?, "a paced-crawl citizen indexes once per wave"
  end

  private

  def staged
    Dir.mktmpdir("coptot-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # The trimmed Liste with its count matched to the 24 records it keeps.
  def stub_liste
    body = File.read(File.join(FIXTURES, "liste.xml")).sub('count="1680"', 'count="24"')
    stub_request(:get, "#{API}/metadata/liste/get/").to_return(status: 200, body: body)
  end

  def stub_transcript(doc_id, body)
    stub_request(:get, "#{API}/transcript/get/?docID=#{doc_id}&pageID=ALL&format=teiraw")
      .to_return(status: 200, body: body)
  end
end
