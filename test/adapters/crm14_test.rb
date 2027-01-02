# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# CRM14 — the Corpus Van Reenen–Mulder of 14th-century Middle Dutch charters
# (middelnederlands.nl). Fixture ground truth (retrieved 2027-01-01,
# test/fixtures/crm14/README.md): listing/0000.json and listing/1000.json are
# two real listing answers trimmed to a few rows (numFound 3856 verbatim);
# charters/ holds three real doc-content answers whole — Halen 1380 (463
# positions, one page), the code-only title E109P 1394 (186 positions, no
# coordinates) and Henis 1397 (2,533 positions, the one charter that needs a
# second page: 0000.json + 2000.json).
class Crm14Test < Minitest::Test
  include StoreTestDB
  include AdapterConformance
  include PacedCrawlUnservedWiring

  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:first_page_path, dir, id) }]
  end

  SLUG = "crm14"
  ADAPTER = Nabu::Adapters::Crm14
  FIXTURES = File.expand_path("../fixtures/crm14", __dir__)
  URN = "urn:nabu:crm14:"
  API = "https://www.middelnederlands.nl/zoeken/search/api/"
  HALEN = "56c6cb38-6098-4a6b-bc66-f05d90ad2495"
  AMSTERDAM = "ae7b30d5-3a71-4d0b-94c6-4a669113e191"
  HENIS = "fe5639b0-e2b1-4d5c-8689-033d20d314df"

  def conformance_adapter = adapter
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = SLUG

  def adapter(**knobs) = ADAPTER.new(delay: 0, sleeper: ->(_seconds) {}, **knobs)

  def document(slug)
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{slug}" }
    refute_nil ref, "no ref for #{slug}"
    adapter.parse(ref)
  end

  def charter_answer(id, start = 0) = File.read(File.join(FIXTURES, "charters", id, format("%04d.json", start)))

  # --- manifest + declarations -----------------------------------------------

  def test_manifest_files_the_unlicensed_annotated_corpus_research_private_and_credits_its_builders
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_match(/\ANo licence stated/, manifest.license)
    assert_includes manifest.credit, "Pieter van Reenen and Maaike Mulder"
    assert_includes manifest.credit, "Instituut voor de Nederlandse Taal"
  end

  def test_the_lane_is_live_paced_priced_and_declared
    spec = ADAPTER::CHARTER_CRAWL
    refute spec.schedule.suspended?
    assert_in_delta 1.0, spec.delay, 0.001
    assert_operator spec.answer_seconds, :>, 0
    assert_equal({ requests: 3_861, delay: 1.0 }, ADAPTER.fetch_declaration)
    assert_equal [spec.schedule], Nabu::PacedCrawl.schedules_of(ADAPTER)
  end

  # --- census ----------------------------------------------------------------

  def test_the_census_reads_every_held_listing_page_in_upstream_order
    census = adapter.census(FIXTURES)
    assert_equal 3856, census[:count], "upstream's own numFound rides verbatim"
    assert_equal [HALEN, "aeb59fca-fe55-40a9-9506-a7f711799ce4", HENIS], census[:records].first(3).map(&:unique_id)
    assert_equal AMSTERDAM, census[:records].last.unique_id
    assert_equal 5, census[:records].size
    assert_empty census[:rejected]
    assert_equal "Amsterdam, Noord-Holland", census[:places]["e109p"]
  end

  def test_titles_read_into_kloeke_code_and_number
    assert_equal({ "type" => "Oorkonde", "year" => 1380, "label" => "Halen, Limburg (BE)", "kloeke" => "P048p",
                   "number" => "1380-01" },
                 ADAPTER.title_parts("Oorkonde - 1380 - Halen, Limburg (BE) (P048p) - nr.1380-01"))
    assert_equal({ "type" => "Oorkonde", "year" => 1394, "label" => nil, "kloeke" => "E109P", "number" => "1394-06" },
                 ADAPTER.title_parts("Oorkonde - 1394 - E109P - nr.1394-06"))
    assert_equal "p048p-1380-01", ADAPTER.slug_for("Oorkonde - 1380 - Halen, Limburg (BE) (P048p) - nr.1380-01", HALEN)
    assert_equal "h584r-1319-01weckx",
                 ADAPTER.slug_for("Oorkonde - 1319 - Veurne of omgeving, West-Vlaanderen (H584r) - nr.1319-01Weckx",
                                  HALEN)
  end

  def test_rows_of_another_collection_are_rejected_by_rule
    assert_nil ADAPTER.rule_for(HALEN, "CRM - oorkonde")
    assert_equal "other-collection", ADAPTER.rule_for(HALEN, "CGR - literair")
    assert_equal "no-id", ADAPTER.rule_for("42", "CRM - oorkonde")
  end

  # --- discover --------------------------------------------------------------

  def test_discover_yields_one_ref_per_held_charter_in_listing_order
    refs = adapter.discover(FIXTURES).to_a
    assert_equal %W[#{URN}p048p-1380-01 #{URN}q158a-1397-01 #{URN}e109p-1394-06], refs.map(&:id)
    assert_equal({ "unique_id" => HALEN }, refs.first.metadata)
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
  end

  def test_a_charter_outside_the_listing_and_strays_are_counted_never_dropped
    staged do |dir|
      FileUtils.cp_r(File.join(dir, "charters", HALEN),
                     File.join(dir, "charters", "00000000-0000-0000-0000-000000000000"))
      File.write(File.join(dir, "notes.txt"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert(skips.notes.any? { |n| n.include?("not in the held listing") })
      assert(skips.notes.any? { |n| n.include?("notes.txt: non-corpus file") })
      assert_equal 3, adapter.discover(dir).count
    end
  end

  def test_a_title_listed_twice_takes_the_unique_id_block
    staged do |dir|
      listing = File.join(dir, "listing", "0000.json")
      answer = JSON.parse(File.read(listing))
      answer["response"]["response"]["docs"][1]["title"] = answer["response"]["response"]["docs"][0]["title"]
      File.write(listing, JSON.generate(answer))
      FileUtils.cp_r(File.join(dir, "charters", HALEN),
                     File.join(dir, "charters", "aeb59fca-fe55-40a9-9506-a7f711799ce4"))
      ids = adapter.discover(dir).map(&:id)
      assert_includes ids, "#{URN}p048p-1380-01-56c6cb38"
      assert_includes ids, "#{URN}p048p-1380-01-aeb59fca"
    end
  end

  def test_an_empty_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_empty adapter.census(dir)[:records]
    end
  end

  # --- parse -----------------------------------------------------------------

  def test_halen_parses_one_passage_per_sentence_in_the_original_spelling
    doc = document("p048p-1380-01")
    assert_equal "dum", doc.language
    assert_equal "Oorkonde - 1380 - Halen, Limburg (BE) (P048p) - nr.1380-01", doc.title
    assert_equal (1..5).map { |n| "#{URN}p048p-1380-01:s#{n}" }, doc.map(&:urn)
    assert doc.first.text.start_with?("Wij Reyner van meensele Joes caneve / heinric van elt_e /")
    assert_equal "0-28", doc.first.annotations["positions"]
    assert_equal(463, doc.sum { |passage| passage.annotations["tokens"].size })
  end

  def test_tokens_carry_lemma_word_class_code_features_and_the_expansion
    tokens = document("p048p-1380-01").first.annotations["tokens"]
    assert_equal({ "form" => "Wij", "lemma" => "wij", "pos" => "VNW", "code" => "404", "feat.getal" => "mv",
                   "feat.persoon" => "1" }, tokens[0])
    assert_equal({ "form" => "elt_e", "expansion" => "eltere", "lemma" => "elter", "pos" => "N", "code" => "021",
                   "feat.ntype" => "eigen", "feat.form" => "-e" }, tokens[9])
    assert_equal({ "form" => "/", "lemma" => "/", "code" => "Punc(ldk)" }, tokens[6])
  end

  def test_metadata_mines_the_year_the_place_the_coordinates_and_the_kloeke_code
    meta = document("p048p-1380-01").metadata
    assert_equal({ "not_before" => 1380, "not_after" => 1380, "raw" => "1380" }, meta["date"])
    assert_equal({ "ancient" => "Halen, Limburg (BE)", "geo" => "50.9622959333,5.11790428205", "kloeke" => "P048p" },
                 meta["place"])
    assert_equal "1380-01", meta["number"]
    assert_equal "oorkonde", meta["type"]
    assert_equal({ "values" => ["Limburg (BE)"] }, meta.dig("facets", "province"))
    assert_equal "https://www.middelnederlands.nl/zoeken/search/item/?id=#{HALEN}", meta["permalink"]
    refute meta.key?("place_from_kloeke")
  end

  def test_a_code_only_title_takes_its_place_name_from_the_census
    meta = document("e109p-1394-06").metadata
    assert_equal({ "ancient" => "Amsterdam, Noord-Holland", "kloeke" => "E109P" }, meta["place"])
    assert meta["place_from_kloeke"]
    assert_nil meta["place_label"]
    assert_equal 1394, meta["year"]
  end

  def test_henis_merges_its_two_pages_and_keeps_the_sentence_that_spans_them
    doc = document("q158a-1397-01")
    tokens = doc.sum { |passage| passage.annotations["tokens"].size }
    assert_equal 2533, tokens, "every position of both doc-content pages, none twice"
    spanning = doc.find { |passage| passage.annotations["positions"] == "1990-2146" }
    refute_nil spanning, "the sentence both pages list is one passage"
    assert_equal 157, spanning.annotations["tokens"].size
    assert_equal doc.map(&:urn).uniq, doc.map(&:urn)
    assert_equal 2533, doc.metadata["tokens"]
  end

  def test_a_missing_second_page_is_a_parse_error_never_a_short_charter
    staged do |dir|
      FileUtils.rm(File.join(dir, "charters", HENIS, "2000.json"))
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}q158a-1397-01" }
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/2000 token\(s\) held of 2533/, error.message)
    end
  end

  # --- fetch (WebMock, no network) -------------------------------------------

  def test_requests_are_the_search_applications_own_json_calls
    listing = JSON.parse(ADAPTER.listing_body(1000))
    assert_equal({ "type" => "simple", "prefix" => "lemma", "text" => "", "f_collection" => ["CRM"] },
                 listing["request"])
    assert_equal({ "start" => 1000, "number" => 1000 }, listing["settings"])
    charter = JSON.parse(ADAPTER.charter_body(HALEN, 2000))
    assert_equal "doc-content", charter["type"]
    assert_equal HALEN, charter.dig("request", "id")
    assert_equal({ "start" => 2000, "number" => 2000 }, charter["settings"])
  end

  def test_a_truncated_listing_aborts_before_any_page_lands
    Dir.mktmpdir do |dir|
      stub_listing(0, File.read(File.join(FIXTURES, "listing", "0000.json")))
      stub_listing(1000, File.read(File.join(FIXTURES, "listing", "1000.json")))
      stub_request(:post, API).with { |request| JSON.parse(request.body)["settings"]["start"] >= 2000 }
                              .to_return(status: 200, body: listing_with_rows(
                                File.read(File.join(FIXTURES, "listing", "1000.json")), []
                              ))
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/TRUNCATED: upstream states numFound 3856, the pages carry 5 unique id/, error.message)
      refute Dir.exist?(File.join(dir, "listing"))
    end
  end

  def test_fetch_crawls_a_slice_on_a_held_listing_paging_the_long_charter
    staged_listing do |dir|
      stub_charter(HALEN, 0, charter_answer(HALEN))
      stub_charter("aeb59fca-fe55-40a9-9506-a7f711799ce4", 0, not_found_answer)
      stub_charter(HENIS, 0, charter_answer(HENIS, 0))
      stub_charter(HENIS, 2000, charter_answer(HENIS, 2000))
      lane = adapter(slice: 3, clock: -> { Time.utc(2027, 1, 1) })
      report = lane.fetch(dir)
      assert_match(/census 5 charter\(s\) \(upstream numFound 3856\) = 5 to crawl \+ 0 rejected by rule — held listing/,
                   report.notes)
      assert_equal %w[0000.json 2000.json], Dir.children(File.join(dir, "charters", HENIS)).sort
      ledger = JSON.parse(File.read(File.join(dir, ".crm14-crawl.json")))
      assert_equal %w[aeb59fca-fe55-40a9-9506-a7f711799ce4], ledger["not-found"]
      assert_equal %W[#{URN}p048p-1380-01 #{URN}q158a-1397-01], lane.discover(dir).map(&:id)
      assert_requested(:post, API, headers: { "User-Agent" => Nabu::WikiFetch::USER_AGENT,
                                              "Content-Type" => "application/json" }, times: 4)
    end
  end

  def test_charter_answers_classify_into_the_ledger_classes
    assert_equal [:ok, nil], ADAPTER.charter_verdict(charter_answer(HALEN))
    assert_equal [:denied, "not-found"], ADAPTER.charter_verdict(not_found_answer)
    assert_equal [:denied, "malformed"], ADAPTER.charter_verdict("<html><body>Service unavailable</body></html>")
    assert_equal [:unserved, nil], ADAPTER.charter_verdict('{"status":"error","response":{"status":"ERROR"}}')
    tokenless = JSON.parse(charter_answer(HALEN))
    tokenless["response"]["mtas"]["page"][0]["list"][0]["data"]["word"] = {}
    assert_equal [:empty, nil], ADAPTER.charter_verdict(JSON.generate(tokenless))
  end

  def test_http_429_is_a_clean_stop
    Dir.mktmpdir do |dir|
      stub_request(:post, API).to_return(status: 429, body: "Too Many Requests")
      assert adapter.send(:fetch_charter!, dir, HALEN).halt?
      refute Dir.exist?(File.join(dir, "charters", HALEN))
    end
  end

  def test_an_upstream_outage_aborts_the_slice_unledgered
    staged_listing do |dir|
      stub_request(:post, API).to_timeout
      error = assert_raises(Nabu::FetchError) { adapter(slice: 5, timeout_backoff: 0).fetch(dir) }
      assert_match(/upstream outage/, error.message)
    end
  end

  # --- idempotency + registry ------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "CRM14", adapter_class: "Nabu::Adapters::Crm14",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 3, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal 3, counts.first
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
  end

  def test_registry_resolves_crm14_unwired_and_deferred
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    refute entry.wired, "unwired until the first crawl is loaded and verified"
    assert entry.index_deferred?, "a paced-crawl citizen indexes once per wave"
  end

  def test_punctuation_mints_no_lemma_key
    spec = Nabu::LemmaKeys.spec_for(SLUG)
    assert spec.skip.call({ "form" => "/", "lemma" => "/", "code" => "Punc(ldk)" })
    refute spec.skip.call({ "form" => "Wij", "lemma" => "wij", "code" => "404" })
  end

  private

  def staged
    Dir.mktmpdir("crm14-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # A tree holding the fixture listing (and its census state) but no charter yet.
  def staged_listing
    staged do |dir|
      FileUtils.rm_rf(File.join(dir, "charters"))
      File.write(File.join(dir, ".crm14-census.json"), "{}\n")
      yield dir
    end
  end

  def listing_with_rows(body, rows)
    answer = JSON.parse(body)
    answer["response"]["response"]["docs"] = rows
    JSON.generate(answer)
  end

  def not_found_answer
    answer = JSON.parse(charter_answer(HALEN))
    answer["response"]["response"]["docs"] = []
    answer["response"]["response"]["numFound"] = 0
    JSON.generate(answer)
  end

  def stub_listing(start, body)
    matcher = lambda do |request|
      payload = JSON.parse(request.body)
      payload["type"] == "documents" && payload.dig("settings", "start") == start
    end
    stub_request(:post, API).with(&matcher).to_return(status: 200, body: body)
  end

  # Upstream lists some features with a null value (seen in the full corpus,
  # not in the fixture charters): the token leaves them out.
  def test_a_feature_with_no_value_is_left_out
    layers = [[0, "t0", "ende"], [0, "lemma", "en"], [0, "feat.getal", nil], [0, "feat.pos", "Conj"]]
    token = adapter.send(:token_for, layers)
    assert_equal({ "form" => "ende", "lemma" => "en", "feat.pos" => "Conj" }, token)
  end

  def stub_charter(id, start, body)
    stub_request(:post, API).with(body: ADAPTER.charter_body(id, start)).to_return(status: 200, body: body)
  end
end
