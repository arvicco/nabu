# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "zlib"

# 한국금석문 (NRICH, portal.nrich.go.kr) under KOGL Type 1 (attribution).
#
# Fixture ground truth (retrieved 2026-12-11, test/fixtures/
# nrich-geumseokmun/README.md): canonical/catalog/ holds two Open API ranges trimmed
# to the sample records (rows-00001-00500.xml: ksm_idx 3 and 1149;
# rows-00501-01000.xml: 2512), the <data> records verbatim; inscriptions/
# holds three record pages trimmed at element boundaries to the record
# sections (gzipped like the fetch stores them) — 3 (이계신도비, 1629: two
# readings, two translations), 1149 (the 1536 Hangul stele of Yi Yuntak:
# Literary Chinese with two Hangul lines), 2512 (Gwanggaeto's stele, 414:
# three of its fifteen readings, footnoted, with glyph images, and one
# translation) — plus 3-pandok.html, the per-text viewer popup (a
# rejected grain).
class NrichGeumseokmunTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance
  include PacedCrawlUnservedWiring

  # The unserved law over the lane's real engine (PacedCrawlUnservedWiring).
  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:page_path, dir, id) }]
  end

  SLUG = "nrich-geumseokmun"
  ADAPTER = Nabu::Adapters::NrichGeumseokmun
  FIXTURES = File.join(Nabu::TestSupport.fixtures(SLUG), "canonical")
  URN = "urn:nabu:nrich-geumseokmun:"
  API = "http://portal.nrich.go.kr/kor/openapi.do?idx=51&firstindex=%d&recordcountperpage=%d"
  PAGE = "https://portal.nrich.go.kr/kor/ksmUsrView.do?menuIdx=584&ksm_idx=%s"
  SAMPLES = %w[3 1149 2512].freeze

  def conformance_adapter = adapter(translations: true)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = SLUG

  def adapter(**knobs) = ADAPTER.new(delay: 0, sleeper: ->(_seconds) {}, **knobs)

  def document(id, **knobs)
    ref = adapter(**knobs).discover(FIXTURES).find { |r| r.id == "#{URN}#{id}" }
    refute_nil ref, "no ref for #{id}"
    adapter(**knobs).parse(ref)
  end

  def passage(doc, urn_tail)
    doc.find { |p| p.urn == "#{doc.urn}:#{urn_tail}" } || flunk("no passage #{urn_tail}")
  end

  # --- manifest + declarations ------------------------------------------------------

  def test_manifest_is_kogl_type_1_attribution_and_credits_the_institute
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "공공누리 제 1유형 : 출처표시", "the API page's own wording, quoted"
    assert_includes manifest.credit, "국립문화유산연구원"
    assert_includes manifest.credit, "한국금석문"
  end

  def test_the_lane_paces_one_request_in_five_seconds
    spec = ADAPTER::PAGE_CRAWL
    assert_in_delta 5.0, spec.delay, 0.001
    assert_equal 500, spec.slice
    assert_equal 4, spec.schedule.slices_per_phase
    refute_predicate spec.schedule, :suspended?
    assert_equal %w[denied no-record timeout-stuck server-error], spec.class_names
  end

  # --- the census ----------------------------------------------------------------------

  def test_an_api_range_reads_into_records_in_the_responses_field_order
    records = ADAPTER.records(File.read(File.join(FIXTURES, "catalog", "rows-00001-00500.xml")))
    assert_equal(%w[3 1149], records.map { |r| r["ksm_idx"] })
    record = records.first
    assert_equal ["1", "이계신도비", "조선", "1629년(인조 7)", "비"],
                 record.values_at("row_num", "name", "era", "date_text", "type")
    assert_equal "\u{F9E1}", record["name_hanja"][0], "the census keeps upstream's compatibility ideograph 李"
    assert_equal "李𡹘神道碑", document("3").metadata["name_hanja"], "the document's metadata is NFC"
    assert_equal %w[371 출처표시], record.values_at("use_scope", "use_scope_name"), "KOGL Type 1, per record"
    assert_equal "http://portal.nrich.go.kr/kor/ksmUsrView.do?menuIdx=584&ksm_idx=3", record["data_link"]
  end

  def test_a_body_that_is_not_the_api_list_is_a_fetch_error
    error = assert_raises(Nabu::FetchError) { ADAPTER.records("Server Error(502)") }
    assert_match(/no <list>/, error.message)
  end

  # --- the axes read off the record ------------------------------------------------------

  def test_the_date_text_yields_every_year_outside_the_reign_glosses
    assert_equal [1629, 1629], ADAPTER.years("1629년(인조 7)")
    assert_equal [1800, 1800], ADAPTER.years("1800년(정조24년)"), "the gloss's own 24년 is not a year"
    assert_equal [1899, 1899], ADAPTER.years("1899(광무 3)")
    assert_equal [545, 550], ADAPTER.years("545(진흥왕 6)~ 550년(진흥왕 11)")
    assert_equal [552, 732], ADAPTER.years("552년(진흥왕 13), 612년(진평왕 34), 672년(문무왕 12), 732년(성덕왕 31) 추정")
    assert_equal [538, 663], ADAPTER.years("538~663년(사비기(泗?期))"), "a nested gloss"
    assert_equal [265, 316], ADAPTER.years("265~316년 추정")
    assert_equal [501, 600], ADAPTER.years("6세기 경")
    assert_equal [-108, -108], ADAPTER.years("기원전 108년")
    assert_nil ADAPTER.years("미상")
    assert_nil ADAPTER.years("중국 한대(漢代)")
  end

  # A text whose years stand only inside its parenthesis (the period's own
  # gloss: every such 연대 value of the live catalog, 2026-12-28) is dated
  # by them; a parenthesis naming no year still leaves the era to answer.
  def test_years_only_inside_the_parenthesis_date_the_text
    assert_equal [475, 538], ADAPTER.years("웅진기(熊津期 : 475~538)")
    assert_equal [538, 663], ADAPTER.years("사비기(泗?期 : 538~663)")
    assert_equal [1115, 1234], ADAPTER.years("중국 금대(金代; 1115~1234년)")
    assert_equal [901, 1000], ADAPTER.years("고려 초(10세기)")
    assert_nil ADAPTER.years("중국 후한(後漢)")
    assert_nil ADAPTER.years("조선(인조 7)"), "a reign year in a gloss is no year of the era"
  end

  def test_the_genre_is_the_term_the_name_ends_in
    assert_equal "신도비", ADAPTER.genre("이계신도비")
    assert_equal "묘갈", ADAPTER.genre("이유상묘갈")
    assert_equal "묘지명", ADAPTER.genre("최충헌 묘지명"), "the longest term"
    assert_equal "영비", ADAPTER.genre("서울 이윤탁 한글영비")
    assert_equal "선정비", ADAPTER.genre("관찰사이공선정비-2")
    assert_nil ADAPTER.genre("광개토왕릉비"), "a bare 비 names no genre"
    assert_nil ADAPTER.genre("청동 거울")
  end

  def test_a_line_is_read_by_its_script_and_an_editors_head_by_its_reading
    assert_equal "lzh", ADAPTER.line_language("府君諱允濯字濯之本星山", "lzh")
    assert_equal "ko", ADAPTER.line_language("이▧글모▧▧사▧▧려알위노라", "lzh")
    assert_equal "lzh", ADAPTER.line_language("[전면]", "lzh"), "a bracketed head speaks for no language"
    assert_equal "lzh", ADAPTER.line_language("(第一面)", "lzh")
  end

  # --- discover ---------------------------------------------------------------------------

  def test_discover_yields_the_inscriptions_and_skips_the_popup_by_rule
    refs = adapter.discover(FIXTURES).to_a
    assert_equal SAMPLES.map { |id| "#{URN}#{id}" }, refs.map(&:id)
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("3-pandok.html") && n.include?("skipped by rule") })
  end

  def test_with_translations_on_each_open_record_mints_its_ko_sibling
    ids = adapter(translations: true).discover(FIXTURES).map(&:id)
    assert_equal SAMPLES.flat_map { |id| ["#{URN}#{id}", "#{URN}#{id}-ko"] }, ids
  end

  def test_a_record_under_a_non_commercial_kogl_type_keeps_its_translations_out
    staged do |dir|
      rows = File.join(dir, "catalog", "rows-00001-00500.xml")
      xml = File.read(rows)
      File.write(rows, xml.sub("<md_data20><![CDATA[371]]></md_data20><md_data21><![CDATA[출처표시]]>",
                               "<md_data20><![CDATA[374]]></md_data20><md_data21><![CDATA[출처표시+상업적 이용금지+변경금지]]>"))
      ids = adapter(translations: true).discover(dir).map(&:id)
      assert_includes ids, "#{URN}3"
      refute_includes ids, "#{URN}3-ko", "Type 4 (no derivatives, non-commercial): the reading only"
      assert_includes ids, "#{URN}1149-ko"
    end
  end

  def test_a_record_with_no_reading_is_skipped_by_rule
    staged do |dir|
      html = page_html(dir, "1149")
      rows = html.scan(%r{<tr>(?:(?!</tr>).)*?panDokChkBox(?:(?!</tr>).)*?</tr>}m)
      readings = rows.grep(/<td>\s*판독문\s*</)
      assert_equal 2, readings.size
      write_page(dir, "1149", readings.reduce(html) { |page, row| page.sub(row, "") })
      ids = adapter(translations: true).discover(dir).map(&:id)
      refute_includes ids, "#{URN}1149"
      refute_includes ids, "#{URN}1149-ko", "no translation sibling without its inscription"
      skips = adapter.discovery_skips(dir)
      assert(skips.notes.any? { |n| n.include?("1149.html.gz") && n.include?("no 판독문") })
    end
  end

  # A census record the portal served no record page for (ledgered by the
  # crawl) is counted, never dropped silently.
  def test_a_ledgered_census_record_is_a_counted_skip
    staged do |dir|
      FileUtils.rm(File.join(dir, "inscriptions", "1149.html.gz"))
      File.write(File.join(dir, ".nrich-geumseokmun-crawl.json"), JSON.generate("no-record" => ["1149"]))
      refute_includes adapter.discover(dir).map(&:id), "#{URN}1149"
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.skipped_by_rule, "the popup and the ledgered record"
      assert_equal 0, skips.unrecognized
      assert_includes skips.notes, "1149: the portal served no record page (ledgered no-record) — nothing to " \
                                   "mint, skipped by rule"
    end
  end

  def test_a_stray_file_is_unrecognized_loudly
    staged do |dir|
      File.write(File.join(dir, "inscriptions", "notes.txt"), "x")
      File.write(File.join(dir, "catalog", "list.xls"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_equal 0, adapter.discovery_skips(dir).unrecognized
    end
  end

  def test_pages_without_their_census_still_parse_and_say_so
    staged do |dir|
      FileUtils.rm_r(File.join(dir, "catalog"))
      refs = adapter.discover(dir).to_a
      assert_equal 3, refs.size
      assert(adapter.discovery_skips(dir).notes.any? { |n| n.include?("census was never fetched") })
      doc = adapter.parse(refs.first)
      assert_equal "이계신도비(李𡹘神道碑)", doc.title
    end
  end

  # --- parse ---------------------------------------------------------------------------------

  def test_a_reading_mints_one_passage_per_line_cited_by_its_pan_idx
    doc = document("3")
    assert_equal "이계신도비(李𡹘神道碑)", doc.title
    assert_equal "lzh", doc.language
    assert_equal 89, doc.size
    first = passage(doc, "15272.1")
    assert_equal "延安 李公 𡹘 神道碑", first.text
    assert_equal({ "reader" => "『가평군 금석문집』" }, first.annotations)
    assert_equal "大匡輔國崇祿大夫▨▨部右議政▨▨▨經筵事監春秋館事 申 欽 撰", passage(doc, "15272.3").text,
                 "the illegible ▨ kept verbatim"
    assert_equal %w[15272 15271], doc.map { |p| p.urn[/:(\d+)\.\d+\z/, 1] }.uniq, "both readings, page order"
    assert(doc.all? { |p| p.language == "lzh" })
  end

  def test_the_record_carries_its_axes
    meta = document("3").metadata
    assert_equal({ "not_before" => 1629, "not_after" => 1629, "raw" => "1629년(인조 7)" }, meta["date"])
    assert_equal "경기도 가평군 상면 태봉리", meta["place"], "the find-spot (출토지)"
    assert_equal "경기도 가평군 상면 태봉리 295", meta["location"], "the present location rides metadata only"
    assert_equal %w[조선 비 돌 신도비], meta.values_at("era", "type", "material", "genre")
    assert_equal({ "composer" => "신흠(申欽)", "calligrapher" => "제액 : 김상용(金尙容) 본문 : 이홍주(李弘胄)" },
                 meta["makers"], "the engraver is 미상 — no claim")
    assert_equal({ "kogl_code" => "371", "terms" => "출처표시" }, meta["license"])
    assert_equal({ "era" => { "value" => "조선" }, "type" => { "value" => "비" }, "material" => { "value" => "돌" },
                   "designation" => { "value" => "비지정유산" }, "genre" => { "value" => "신도비" } }, meta["facets"])
    assert_match(/\A이계\(1528~1593\)의 신도비명이다/, meta["overview"])
    assert_equal "https://portal.nrich.go.kr/kor/ksmUsrView.do?menuIdx=584&ksm_idx=3", meta["source_url"]
  end

  def test_a_date_naming_no_year_falls_back_to_the_era
    staged do |dir|
      write_page(dir, "3", page_html(dir, "3").sub("<dd>1629년(인조 7)</dd>", "<dd>미상</dd>"))
      FileUtils.rm_r(File.join(dir, "catalog")) # the census record's own 연대 would answer first
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}3" }
      meta = adapter.parse(ref).metadata
      assert_equal({ "not_before" => 1392, "not_after" => 1897, "raw" => "era: 조선" }, meta["date"])
      refute meta.key?("date_text"), "미상 is no date text"
    end
  end

  def test_the_hangul_lines_of_a_chinese_reading_read_ko
    doc = document("1149")
    assert_equal "lzh", doc.language
    hangul = passage(doc, "10755.31")
    assert_equal ["ko", "이▧글모▧▧사▧▧려알위노라"], [hangul.language, hangul.text]
    assert_equal "lzh", passage(doc, "10755.1").language, "[전면] — an editor's head"
    assert_equal "ko", passage(doc, "757.7").language, "靈碑 녕▧비라 … — the Hangul outnumbers the Han"
    assert_equal({ "ko" => 4, "lzh" => 42 }, doc.map(&:language).tally.sort.to_h)
  end

  def test_footnotes_leave_the_text_and_glyph_images_keep_their_place
    doc = document("2512")
    assert_equal "※", passage(doc, "8495.1").text, "the footnote marker after ※ is gone"
    assert(doc.none? { |p| p.text.match?(/fnref|↩|<sup/) })
    glyph = passage(doc, "8495.5")
    assert glyph.text.end_with?("王王於忽本東〓履")
    assert_equal %w[8495_001], glyph.annotations["glyph_images"]
    assert_equal %w[8495_002], passage(doc, "8495.20").annotations["glyph_images"]
    meta = doc.metadata
    assert_equal 145, meta["footnotes"]
    assert_equal({ "not_before" => 414, "not_after" => 414, "raw" => "414년(장수왕 3)" }, meta["date"])
    assert_nil meta["genre"]
    assert_equal %w[노태돈 李亨求 水谷悌二郞], meta["readers"]
  end

  def test_the_translation_sibling_is_korean_line_by_line
    doc = document("3-ko", translations: true)
    assert_equal "ko", doc.language
    assert_equal "이계신도비(李𡹘神道碑) — 해석문 (Korean translation)", doc.title
    assert_equal "translation", doc.metadata["kind"]
    assert_equal ["『가평군 금석문집』", "김혜완"], doc.metadata["translators"]
    assert_equal "연안(延安) 이공(李公) 계(𡹘) 신도비(神道碑)", passage(doc, "15274.1").text
    assert(doc.all? { |p| p.language == "ko" })
    refute doc.metadata.key?("date"), "a translation sibling makes no axis claim"
  end

  def test_a_page_that_is_not_a_record_page_is_a_parse_error
    staged do |dir|
      write_page(dir, "3", "<html><body>maintenance</body></html>")
      ref = adapter.discover(dir).to_a.find { |r| r.id == "#{URN}1149" }
      refute_nil ref
      assert_raises(Nabu::ParseError) do
        adapter.parse(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN}3",
                                            path: File.join(dir, "inscriptions", "3.html.gz"), metadata: {}))
      end
    end
  end

  # --- fetch (WebMock, no network) --------------------------------------------------------------

  def test_fetch_censuses_the_api_then_takes_the_pages_and_ledgers_a_non_record
    Dir.mktmpdir do |dir|
      stub_census
      stub_page("3")
      stub_request(:get, format(PAGE, "1149")).to_return(status: 200, body: "<html><body>검색</body></html>")
      report = adapter.fetch(dir)
      assert File.file?(File.join(dir, "catalog", "rows-00001-00500.xml"))
      assert File.file?(File.join(dir, "inscriptions", "3.html.gz"))
      refute File.exist?(File.join(dir, "inscriptions", "1149.html.gz"))
      ledger = JSON.parse(File.read(File.join(dir, ".nrich-geumseokmun-crawl.json")))
      assert_equal ["1149"], ledger["no-record"]
      assert_match(/census 2 API records in 1 range/, report.notes)
      assert_equal 1, adapter.discover(dir).count
    end
  end

  def test_the_census_asks_range_after_range_until_one_comes_back_short
    Dir.mktmpdir do |dir|
      full = "<?xml version=\"1.0\" encoding=\"utf-8\"?><list>#{(1..500).map { |n| data_row(n) }.join}</list>"
      stub_request(:get, format(API, 1, 500)).to_return(status: 200, body: full)
      stub_request(:get, format(API, 501, 1000))
        .to_return(status: 200, body: File.read(File.join(FIXTURES, "catalog", "rows-00501-01000.xml")))
      stub_request(:get, /ksmUsrView\.do/).to_return(status: 404, body: "Not Found")
      adapter(only: %w[2512]).fetch(dir)
      assert_requested :get, format(API, 501, 1000), times: 1
      assert_equal 501, adapter.census(dir).size
    end
  end

  # The crawl-list hook the trickle runner calls before its first slice:
  # a never-synced tree gets its API census; a held one is left alone.
  def test_the_crawl_list_hook_fetches_the_census_only_when_none_is_held
    Dir.mktmpdir do |dir|
      assert Nabu::PacedCrawl.seeds_census?(adapter)
      assert adapter.paced_crawls(dir).values.all?(&:universe_empty?), "a never-synced tree holds no list"
      stub_census
      lines = []
      note = adapter.ensure_crawl_census!(dir, progress: ->(line) { lines << line })
      assert_equal "census 2 API records in 1 range(s)", note
      assert_match(/census: http/, lines.join)
      refute adapter.paced_crawls(dir).values.any?(&:universe_empty?), "the crawl now has its list"
      assert_nil adapter.ensure_crawl_census!(dir), "a held census is not fetched again"
      assert_requested :get, format(API, 1, 500), times: 1
      refute File.exist?(File.join(dir, "inscriptions")), "the hook fetches no page"
    end
  end

  def test_the_crawl_list_hook_raises_when_the_census_answers_nothing
    Dir.mktmpdir do |dir|
      stub_request(:get, format(API, 1, 500)).to_return(status: 200, body: "<?xml version=\"1.0\"?><list></list>")
      error = assert_raises(Nabu::FetchError) { adapter.ensure_crawl_census!(dir) }
      assert_match(/answered no record/, error.message)
    end
  end

  def test_a_census_answering_no_record_aborts_before_anything_lands
    Dir.mktmpdir do |dir|
      stub_request(:get, format(API, 1, 500)).to_return(status: 200, body: "<?xml version=\"1.0\"?><list></list>")
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/answered no record/, error.message)
      refute File.exist?(File.join(dir, "catalog"))
    end
  end

  def test_a_census_far_shorter_than_the_held_one_aborts
    staged do |dir|
      held = File.read(File.join(dir, "catalog", "rows-00001-00500.xml"))
      stub_request(:get, format(API, 1, 500))
        .to_return(status: 200, body: "<?xml version=\"1.0\"?><list>#{data_row(7)}</list>")
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/answered 1 records against 3 held/, error.message)
      assert_equal held, File.read(File.join(dir, "catalog", "rows-00001-00500.xml")), "the held census stays"
    end
  end

  def test_a_failing_api_is_a_fetch_error
    Dir.mktmpdir do |dir|
      stub_request(:get, format(API, 1, 500)).to_return(status: 502, body: "Server Error(502)")
      assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
    end
  end

  def test_a_second_fetch_asks_only_for_what_is_missing
    Dir.mktmpdir do |dir|
      stub_census
      stub_page("3")
      stub_page("1149")
      adapter(only: %w[3]).fetch(dir)
      assert_requested :get, format(PAGE, "3"), times: 1
      assert_not_requested :get, format(PAGE, "1149")
      adapter.fetch(dir)
      assert_requested :get, format(PAGE, "3"), times: 1
      assert_requested :get, format(PAGE, "1149"), times: 1
      assert_equal 2, adapter.discover(dir).count
    end
  end

  def test_an_upstream_outage_aborts_the_slice_unledgered
    Dir.mktmpdir do |dir|
      stub_request(:get, format(API, 1, 500))
        .to_return(status: 200, body: "<?xml version=\"1.0\"?><list>#{(1..4).map { |n| data_row(n) }.join}</list>")
      stub_request(:get, /ksmUsrView\.do/).to_return(status: 503, body: "down")
      error = assert_raises(Nabu::FetchError) { adapter(timeout_backoff: 0).fetch(dir) }
      assert_match(/upstream outage/, error.message)
      ledger = JSON.parse(File.read(File.join(dir, ".nrich-geumseokmun-crawl.json")))
      assert_empty ledger["server-error"].to_a
    end
  end

  # --- idempotency + registry ------------------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "한국금석문", adapter_class: ADAPTER.name,
                                        license_class: "attribution")
    loader = -> { Nabu::Store::Loader.new(db: catalog, source: source) }
    first = loader.call.load_from(adapter(translations: true), workdir: FIXTURES, full: true)
    assert_equal 6, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal [6, 89 + 47 + 46 + 51 + 145 + 16], counts
    revisions = catalog[:documents].select_hash(:urn, :revision)
    loader.call.load_from(adapter(translations: true), workdir: FIXTURES, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_the_source_wired_with_translations
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync and the CJK lane append"
    assert entry.translations, "the -ko siblings ride the registry's translations flag"
    assert entry.index_deferred?, "a paced crawl: the index runs once after the load"
  end

  private

  # A scratch copy of the fixture tree.
  def staged
    Dir.mktmpdir("nrich-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  def page_html(dir, id)
    Zlib.gunzip(File.binread(File.join(dir, "inscriptions", "#{id}.html.gz"))).force_encoding(Encoding::UTF_8)
  end

  def write_page(dir, id, html)
    Zlib::GzipWriter.open(File.join(dir, "inscriptions", "#{id}.html.gz")) { |gz| gz.write(html) }
  end

  def stub_census
    stub_request(:get, format(API, 1, 500))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "catalog", "rows-00001-00500.xml")))
  end

  def stub_page(id)
    stub_request(:get, format(PAGE, id)).to_return(status: 200, body: page_html(FIXTURES, id))
  end

  # A minimal API record in the response's shape (census-size tests only).
  def data_row(num)
    "<data><md_data1><![CDATA[#{num}]]></md_data1><md_data2><![CDATA[#{100_000 + num}]]></md_data2></data>"
  end
end
