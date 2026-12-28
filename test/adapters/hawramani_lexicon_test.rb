# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "zlib"

# hawramani-lexicon: The Arabic Lexicon (arabiclexicon.hawramani.com), the
# classical Arabic dictionaries entry by entry — one post per headword
# spelling carrying every component's entries; the admitted components'
# index pages are the census, each post is fetched once, one dictionary
# shelf per component. Dictionary-shaped, so the passage conformance
# suite's checks are mirrored for the dictionary shape (the lane-lexicon
# precedent); the paced-crawl conformance drives the entry lane through
# its real wiring.
#
# Fixture ground truth (retrieved 2026-12-13, test/fixtures/hawramani-
# lexicon/README.md): four index pages (Lisān, Tāj, al-Tahānawī trimmed to
# three links each; Ibn Qutayba's whole 17), and four entry posts — أَبأ
# (Lisān), القلم (al-Tahānawī, al-Munāwī, Ibn Qutayba), and two
# rejected-grain specimens: القَلَم (only al-Barakatī, contemporary) and
# ابد (only Lane's Lexicon, a duplicate of lane-lexicon).
class HawramaniLexiconTest < Minitest::Test
  include StoreTestDB
  include PacedCrawlConformance

  SLUG = "hawramani-lexicon"
  ADAPTER = Nabu::Adapters::HawramaniLexicon
  FIXTURES = File.join(Nabu::TestSupport.fixtures(SLUG), "canonical")
  BASE = "https://arabiclexicon.hawramani.com"
  QALAM = "%d8%a7%d9%84%d9%82%d9%84%d9%85"
  ABA = "%d8%a3%d9%8e%d8%a8%d8%a3"

  def adapter(**knobs) = ADAPTER.new(delay: 0, sleeper: ->(_seconds) {}, timeout_backoff: 0, **knobs)

  def documents(workdir = FIXTURES)
    adapter.discover(workdir).to_h { |ref| [ref.metadata["component"], adapter.parse(ref)] }
  end

  # --- manifest + declarations -----------------------------------------------------

  def test_manifest_is_open_on_the_footers_public_domain_statement
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "open", manifest.license_class
    assert_includes manifest.license, "All texts belong to the public domain.", "the footer quoted verbatim"
    assert_includes manifest.credit, "Hawramani"
    assert_equal "#{BASE}/", manifest.upstream_url
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_the_lane_paces_one_request_in_five_seconds
    spec = ADAPTER::ENTRY_CRAWL
    assert_in_delta 5.0, spec.delay, 0.001
    assert_equal 720, spec.slice, "a slice is one hour at that pace"
    assert_equal %w[denied no-entry timeout-stuck server-error], spec.class_names
    refute_predicate spec.schedule, :suspended?
  end

  def test_the_components_table_admits_the_classical_and_public_domain_works_only
    assert_equal 51, ADAPTER::COMPONENTS.size, "the dictionary listing's 51 works"
    assert_equal 40, ADAPTER::ADMITTED.size
    excluded = ADAPTER::COMPONENTS.reject(&:admitted?)
    assert_equal %w[lane], excluded.select { |c| c.verdict == :duplicate }.map(&:code), "Lane is held as lane-lexicon"
    assert_equal(10, excluded.count { |c| c.verdict == :contemporary })
    assert_includes excluded.map(&:code), "al-tarifat-al-fiqhiya"
    assert_equal ADAPTER::COMPONENTS.map(&:code).uniq, ADAPTER::COMPONENTS.map(&:code)
    assert_equal "fr", ADAPTER::BY_CODE.fetch("dozy-supplement").meta_language
  end

  def test_a_post_link_maps_to_the_sites_lowercase_percent_encoding
    assert_equal QALAM, ADAPTER.post_id("#{BASE}/#{QALAM}/?book=30")
    assert_equal QALAM, ADAPTER.post_id("#{BASE}/#{QALAM.upcase}/")
    assert_equal QALAM, ADAPTER.post_id("#{BASE}/القلم/"), "an unencoded link encodes the same"
    assert_equal "101", ADAPTER.post_id("#{BASE}/101/")
  end

  # --- the census ----------------------------------------------------------------------

  def test_an_index_page_lists_its_posts_in_its_own_order
    ids = ADAPTER.index_ids(File.read(File.join(FIXTURES, "indexes", "lisan-al-arab.html")))
    assert_equal ["%d8%a3", ABA, "%d8%a3%d8%a8%d8%a8"], ids
    assert_equal 17, ADAPTER.index_ids(File.read(File.join(FIXTURES, "indexes", "risalat-al-khatt.html"))).size
  end

  def test_the_universe_is_the_union_of_the_admitted_indexes_each_post_once
    universe = adapter.universe(FIXTURES)
    assert_equal 17 + 3 + 2 + 2, universe.size, "القلم (Qutayba and al-Tahānawī) and أ (Lisān and Tāj) once"
    assert_equal universe.uniq, universe
    assert_equal ADAPTER.index_ids(File.read(File.join(FIXTURES, "indexes", "risalat-al-khatt.html"))),
                 universe.first(17), "Ibn Qutayba (d. 885) first: the components in the table's order"
  end

  # --- discover --------------------------------------------------------------------

  def test_discover_mints_one_shelf_per_component_with_a_held_post
    refs = adapter.discover(FIXTURES).to_a
    assert_equal %w[risalat-al-khatt lisan-al-arab kashshaf-istilahat].map { |c| "#{SLUG}:#{c}" }, refs.map(&:id)
    lisan = refs.find { |ref| ref.metadata["component"] == "lisan-al-arab" }
    assert_equal({ "component" => "lisan-al-arab", "listed" => 3, "held" => 1, "refused" => 0 }, lisan.metadata)
    assert_equal File.expand_path(File.join(FIXTURES, "indexes", "lisan-al-arab.html")), lisan.path
  end

  def test_discovery_skips_count_the_excluded_posts_and_the_components_still_to_come
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized, skips.notes.inspect
    notes = skips.notes.join("\n")
    assert_match(/taj-al-arus: awaiting the crawl — 0 of 3 posts held/, notes)
    assert_match(/al-tawqif: index page not held — awaiting the census/, notes)
    assert_equal 36, skips.notes.count { |n| n.include?("awaiting the census") }, "40 admitted, 4 indexes held"
    barakati = "entries/%d8%a7%d9%84%d9%82%d9%8e%d9%84%d9%8e%d9%85.html.gz: carries only excluded components " \
               "(al-Taʿrīfāt al-Fiqhīya, al-Barakatī (d. 1975 CE): contemporary, in copyright — excluded) " \
               "— skipped by rule"
    assert_includes skips.notes, barakati
    lane = skips.notes.find { |n| n.start_with?("entries/%d8%a7%d8%a8%d8%af.html.gz: carries only excluded") }
    assert_match(/Arabic-English Lexicon, Edward William Lane .*lane-lexicon.*duplicate\) — skipped by rule\z/, lane)
    assert_equal 36 + 1 + 2, skips.skipped_by_rule
  end

  def test_an_excluded_components_index_and_a_stray_are_classified
    staged do |dir|
      File.write(File.join(dir, "indexes", "al-mujam-al-wasit.html"), "<html></html>")
      File.write(File.join(dir, "indexes", "notes.txt"), "x")
      File.write(File.join(dir, "stray.json"), "{}")
      skips = adapter.discovery_skips(dir)
      notes = skips.notes.join("\n")
      assert_match(%r{indexes/al-mujam-al-wasit\.html: the index of an excluded component}, notes)
      assert_match(%r{indexes/notes\.txt: not an index page of a known component}, notes)
      assert_match(/stray\.json: non-corpus file/, notes)
      assert_equal 2, skips.unrecognized
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_equal 0, adapter.discovery_skips(dir).unrecognized
    end
  end

  # --- parse -----------------------------------------------------------------------

  def test_an_entry_is_its_components_definition_under_the_posts_headword
    lisan = documents.fetch("lisan-al-arab")
    assert_equal "lisan-al-arab", lisan.slug
    assert_equal "ara", lisan.language
    assert_equal "Lisān al-ʿArab — Ibn Manẓūr (d. 1311 CE)", lisan.title
    assert_equal 1, lisan.size
    entry = lisan.entries.first
    assert_equal "7", entry.entry_id, "the post id, the site's ?p=7"
    assert_equal "أَبأ", entry.headword
    assert_equal "أَبأ", entry.key_raw
    assert_equal Nabu::Normalize.search_form("أَبأ", language: "ara"), entry.headword_folded
    assert entry.body.start_with?("أَبأ: قال الشيخ أَبو محمد بن بَرِّي رحِمه اللّه: الأَبَاءة لأَِجَمَةِ القَصَبِ")
    assert entry.body.end_with?("والكِساء لأَنه من الكُسْوة، واللّه أَعلم.")
    assert_equal({ "post_id" => "7", "permalink" => "#{BASE}/?p=7#6a2df4" }, entry.annotations)
    refute_includes entry.body, "الأَبَاءَةُ، كَعَبَاءَةٍ", "the related block's Tāj entry is another post's"
  end

  def test_a_shared_post_feeds_each_component_its_own_entry
    docs = documents
    qutayba = docs.fetch("risalat-al-khatt").entries.first
    tahanawi = docs.fetch("kashshaf-istilahat").entries.first
    assert_equal %w[37696 37696], [qutayba.entry_id, tahanawi.entry_id]
    assert_equal "#{BASE}/?p=37696#d36270", qutayba.annotations["permalink"]
    assert_equal "#{BASE}/?p=37696#53c93f", tahanawi.annotations["permalink"]
    assert qutayba.body.start_with?("أبو محمد عبد الله بن مسلم بن قتيبة الدَّينوري في ذكر الخط والقلم.\n" \
                                    "قال أبو محمد المذكور:"), "block elements break lines"
    assert tahanawi.body.start_with?("القلم:\n[في الانكليزية] Divinatory arrwow ،lot ،first mtellect\n"),
           "<br> breaks lines; the typists' slips stay verbatim"
    refute docs.key?("al-tawqif"), "al-Munāwī's entry on the same post waits for its index"
  end

  def test_every_entry_is_nfc_and_ids_are_unique_and_stable
    first = documents.transform_values { |doc| doc.entries.map { |e| [e.entry_id, e.headword, e.body] } }
    second = documents.transform_values { |doc| doc.entries.map { |e| [e.entry_id, e.headword, e.body] } }
    assert_equal first, second
    first.each_value do |rows|
      assert_equal rows.map(&:first).uniq, rows.map(&:first)
      rows.each do |_id, headword, body|
        assert_equal headword.unicode_normalize(:nfc), headword
        assert_equal body.unicode_normalize(:nfc), body
        refute_empty body
      end
    end
  end

  def test_a_second_entry_of_one_component_on_one_post_takes_an_ordinal
    staged do |dir|
      path = File.join(dir, "entries", "#{ABA}.html.gz")
      html = Zlib.gunzip(File.binread(path)).force_encoding(Encoding::UTF_8)
      container = html[%r{<div id="6a2df4c4305d1438791dfd6d7889825b".*?</div>\s*</div>}m]
      doubled = html.sub(container, container + container.sub("6a2df4c4305d1438791dfd6d7889825b", "f" * 32))
      File.binwrite(path, Zlib.gzip(doubled))
      ids = documents(dir).fetch("lisan-al-arab").entries.map(&:entry_id)
      assert_equal %w[7 7.2], ids
    end
  end

  def test_a_held_page_that_is_not_an_entry_post_is_a_parse_error
    staged do |dir|
      File.binwrite(File.join(dir, "entries", "#{ABA}.html.gz"), Zlib.gzip("<html><body>maintenance</body></html>"))
      ref = adapter.discover(dir).find { |r| r.metadata["component"] == "lisan-al-arab" }
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/not an entry post/, error.message)
    end
  end

  # --- fetch (WebMock, no network) ---------------------------------------------------

  def test_fetch_reads_the_census_then_takes_each_post_once_and_ledgers_the_refusals
    Dir.mktmpdir do |dir|
      stub_request(:get, %r{\A#{BASE}/[^/]+/\z}).to_return(status: 404, body: "Not found")
      stub_index("risalat-al-khatt", "ibn-qutayba-al-dinawari-risalat-al-khatt-wa-l-qalam")
      stub_index("kashshaf-istilahat", "al-tahanawi-kashshaf-is%e1%b9%adilahat-al-funun-wa-l-ulum")
      stub_post(QALAM)
      stub_request(:get, "#{BASE}/%d8%a7%d9%84%d9%82%d9%84%d8%b9/").to_return(status: 503, body: "busy")
      stub_request(:get, "#{BASE}/%d8%a7%d9%84%d9%82%d9%86%d9%91/").to_return(status: 200, body: "<html>busy</html>")
      report = adapter(components: %w[risalat-al-khatt kashshaf-istilahat]).fetch(dir)
      assert_match(/census: 2 index page\(s\), 20 headword links/, report.notes)
      assert File.file?(File.join(dir, "indexes", "kashshaf-istilahat.html"))
      assert File.file?(File.join(dir, "entries", "#{QALAM}.html.gz"))
      assert_requested :get, "#{BASE}/#{QALAM}/", times: 1
      ledger = JSON.parse(File.read(File.join(dir, ".hawramani-lexicon-crawl.json")))
      assert_equal 16, ledger["denied"].size
      assert_empty ledger["no-entry"], "a 200 that is no entry post is no verdict"
      assert_empty ledger["server-error"]
      assert_equal %w[%d8%a7%d9%84%d9%82%d9%84%d8%b9 %d8%a7%d9%84%d9%82%d9%86%d9%91],
                   ledger.fetch(Nabu::PacedCrawl::UNSERVED).keys.sort,
                   "a persistent 5xx and a 200 that is no entry post: recorded not served, asked again next sync"
      refs = adapter(components: %w[risalat-al-khatt kashshaf-istilahat]).discover(dir).to_a
      assert_equal [{ "component" => "risalat-al-khatt", "listed" => 17, "held" => 1, "refused" => 16 },
                    { "component" => "kashshaf-istilahat", "listed" => 3, "held" => 1, "refused" => 0 }],
                   refs.map(&:metadata)
    end
  end

  def test_a_second_fetch_asks_only_for_what_is_missing
    Dir.mktmpdir do |dir|
      stub_request(:get, %r{\A#{BASE}/[^/]+/\z}).to_return(status: 200, body: entry_body)
      stub_index("risalat-al-khatt", "ibn-qutayba-al-dinawari-risalat-al-khatt-wa-l-qalam")
      stub_post(QALAM)
      knobs = { components: %w[risalat-al-khatt] }
      adapter(only: [QALAM], **knobs).fetch(dir)
      assert_requested :get, "#{BASE}/#{QALAM}/", times: 1
      assert_equal 1, Dir.children(File.join(dir, "entries")).size
      adapter(**knobs).fetch(dir)
      assert_requested :get, "#{BASE}/#{QALAM}/", times: 1
      assert_requested :get, %r{\A#{BASE}/%d8%a7%d9%84%d8%a8%d9%8e%d8%b1%d9%92%d9%8a%d9%8f/\z}i, times: 1
      assert_equal 17, Dir.children(File.join(dir, "entries")).size
    end
  end

  def test_the_crawl_list_hook_fetches_only_the_missing_index_pages
    Dir.mktmpdir do |dir|
      knobs = { components: %w[risalat-al-khatt lisan-al-arab] }
      assert Nabu::PacedCrawl.seeds_census?(adapter)
      assert adapter(**knobs).paced_crawls(dir).values.all?(&:universe_empty?), "a never-synced tree holds no list"
      stub_index("risalat-al-khatt", "ibn-qutayba-al-dinawari-risalat-al-khatt-wa-l-qalam")
      stub_index("lisan-al-arab", "ibn-manzur-lisan-al-arab")
      lines = []
      note = adapter(**knobs).ensure_crawl_census!(dir, progress: ->(line) { lines << line })
      assert_equal "census: 2 index page(s), 20 headword links", note
      assert_match(%r{index: #{BASE}/ibn-manzur-lisan-al-arab/}, lines.join)
      refute adapter(**knobs).paced_crawls(dir).values.any?(&:universe_empty?), "the crawl now has its list"
      assert_nil adapter(**knobs).ensure_crawl_census!(dir), "held index pages are not fetched again"
      assert_requested :get, "#{BASE}/ibn-manzur-lisan-al-arab/", times: 1
      refute File.exist?(File.join(dir, "entries")), "the hook fetches no post"
    end
  end

  def test_an_index_listing_nothing_aborts_before_anything_lands
    Dir.mktmpdir do |dir|
      stub_index("risalat-al-khatt", "ibn-qutayba-al-dinawari-risalat-al-khatt-wa-l-qalam")
      stub_request(:get, "#{BASE}/ibn-manzur-lisan-al-arab/").to_return(status: 200, body: "<html>maintenance</html>")
      error = assert_raises(Nabu::FetchError) do
        adapter(components: %w[risalat-al-khatt lisan-al-arab]).fetch(dir)
      end
      assert_match(/the lisan-al-arab index lists no headword/, error.message)
      refute File.exist?(File.join(dir, "indexes")), "the good page does not land either"
    end
  end

  def test_an_index_far_shorter_than_the_held_one_aborts
    staged do |dir|
      held = File.read(File.join(dir, "indexes", "risalat-al-khatt.html"))
      dropped = 0
      short = held.gsub(%r{<a class="letter-nav-post-link" href="[^"]*">[^<]*</a>}) do |link|
        (dropped += 1) <= 4 ? "" : link
      end
      stub_request(:get, "#{BASE}/ibn-qutayba-al-dinawari-risalat-al-khatt-wa-l-qalam/")
        .to_return(status: 200, body: short)
      error = assert_raises(Nabu::FetchError) { adapter(components: %w[risalat-al-khatt]).fetch(dir) }
      assert_match(/lists 13 headwords against 17 held/, error.message)
      assert_equal held, File.read(File.join(dir, "indexes", "risalat-al-khatt.html"))
    end
  end

  # --- the paced-crawl conformance (the entry lane's real wiring) ---------------------

  def paced_crawl_engine(dir:, ids:, slice:, script:)
    write_index(dir, ids)
    stub_request(:get, %r{\A#{BASE}/[^/]+/\z}).to_return do |request|
      case script.call(request.uri.path.split("/").reject(&:empty?).last)
      when :ok then { status: 200, body: entry_body }
      when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
      when :empty then { status: 200, body: "<html><body>maintenance</body></html>" }
      when :timeout then raise Net::ReadTimeout
      when :unserved then { status: 500, body: "server error" }
      when :fatal then { status: 400, body: "bad request" }
      end
    end
    adapter(slice: slice, components: %w[lisan-al-arab]).entry_crawl(dir)
  end

  # The lane has no empty verdict: a 200 that is no entry post is not served.
  def paced_crawl_empty_answer? = false

  # The 37 posts the first read ledgered timeout-stuck are asked again
  # once (STUCK_RELEASE); one that times out again stays ledgered.
  def test_the_timeout_stuck_posts_are_asked_again_once
    Dir.mktmpdir do |dir|
      engine = paced_crawl_engine(dir: dir, ids: %w[a b c], slice: 3, script: ->(id) { id == "b" ? :timeout : :ok })
      File.write(engine.ledger_path, JSON.generate("denied" => [], "no-entry" => [], "timeout-stuck" => %w[a b],
                                                   "server-error" => []))
      engine.slice!
      ledger = JSON.parse(File.read(engine.ledger_path))
      assert_equal ["b"], ledger["timeout-stuck"], "a, asked again, was served; b timed out again"
      assert_equal "timeout-stuck-2026-12", ledger.fetch("released").keys.first
      assert File.file?(File.join(dir, "entries", "a.html.gz"))
    end
  end

  def paced_crawl_hold!(dir, id)
    FileUtils.mkdir_p(File.join(dir, "entries"))
    File.binwrite(File.join(dir, "entries", "#{id}.html.gz"), Zlib.gzip(entry_body))
  end

  # --- idempotency + registry ------------------------------------------------------------

  def test_double_load_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "The Arabic Lexicon", adapter_class: ADAPTER.name,
                                        license_class: "open")
    first = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [3, 0], [first.added, first.errored]
    revisions = db[:dictionary_entries].select_hash(:urn, :revision)
    second = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [0, 3, 0], [second.added, second.skipped, second.errored]
    assert_equal revisions, db[:dictionary_entries].select_hash(:urn, :revision)
    assert_includes revisions.keys, "urn:nabu:dict:lisan-al-arab:7"
  ensure
    db&.disconnect
  end

  def test_registry_resolves_the_source_wired_and_deferred
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired once the first sync was verified"
    assert_equal "manual", entry.sync_policy
    assert_equal %w[arabic], entry.axes
    assert entry.index_deferred?
  end

  private

  def staged
    Dir.mktmpdir("hawramani-lexicon-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  def entry_body
    @entry_body ||= Zlib.gunzip(File.binread(File.join(FIXTURES, "entries", "#{ABA}.html.gz")))
  end

  # A held Lisān index whose posts are exactly +ids+.
  def write_index(dir, ids)
    FileUtils.mkdir_p(File.join(dir, "indexes"))
    links = ids.map { |id| %(<a class="letter-nav-post-link" href="#{BASE}/#{id}/?book=3">#{id}</a>) }.join("\n")
    File.write(File.join(dir, "indexes", "lisan-al-arab.html"),
               %(<html><body><div class="letter-nav-wrapper">#{links}</div></body></html>))
  end

  def stub_index(code, upstream)
    stub_request(:get, "#{BASE}/#{upstream}/")
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "indexes", "#{code}.html")))
  end

  def stub_post(id)
    body = Zlib.gunzip(File.binread(File.join(FIXTURES, "entries", "#{id}.html.gz")))
    stub_request(:get, "#{BASE}/#{id}/").to_return(status: 200, body: body)
  end
end
