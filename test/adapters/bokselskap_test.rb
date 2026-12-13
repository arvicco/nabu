# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# Bokselskap (bokselskap.no, Det norske språk- og litteraturselskap) under
# the research_private posture: the files are used by permission in a
# private research library, credited beside every passage, nothing
# republished — so the fixture bytes live under the gitignored
# local/fixtures/bokselskap/ and every data-bearing case SKIPs when they are
# absent (the niupepa mold); public clones pass without the bytes.
#
# Fixture ground truth (retrieved 2026-12-10, local/fixtures/bokselskap/
# README.md): canonical/ is the fetch's tree — catalog/boker.html (the
# catalogue trimmed to the five sample editions + one letter row) and
# catalog/nedlastingsside.html (the download page trimmed to the five html
# zips + Arne's epub/mobi/pdf rows); editions/ holds the five html zips —
# arne.zip and haugtussa.zip verbatim, brand.zip, bylov.zip and kransen.zip
# re-zipped around their XHTML trimmed at element boundaries — plus two
# rejected-grain specimens: arne.epub (the EPUB twin) and
# arne-tittelside.html (an online-reader page).
class BokselskapTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "bokselskap"
  ADAPTER = Nabu::Adapters::Bokselskap
  ROOT = Nabu::TestSupport.local_fixtures(SLUG)
  FIXTURES = File.join(ROOT, "canonical")
  URN = "urn:nabu:bokselskap:"
  BASE = "https://www.bokselskap.no"
  ZIPS = "#{BASE}/wp-content/themes/bokselskap2/tekster/html".freeze
  SAMPLES = %w[arne brand bylov haugtussa kransen].freeze

  def conformance_adapter = adapter
  def conformance_expected_source_id = SLUG

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def adapter(**knobs) = ADAPTER.new(delay: 0, sleeper: ->(_seconds) {}, **knobs)

  def document(slug)
    ref = adapter.discover(conformance_workdir).find { |r| r.id == "#{URN}#{slug}" }
    refute_nil ref, "no ref for #{slug}"
    adapter.parse(ref)
  end

  def passage(doc, text)
    doc.find { |p| p.text == text } || flunk("no passage reads #{text.inspect}")
  end

  # --- manifest + declarations (run everywhere, no bytes) ----------------------

  def test_manifest_is_research_private_and_credits_the_library
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_match(/nothing republished/i, manifest.license)
    assert_match(/credited beside every passage/i, manifest.license)
    refute_match(/\b20\d\d-\d\d-\d\d\b|by e-?mail|Wiger/i, manifest.license,
                 "terms + credit only — never who granted it, when, or how")
    assert_includes manifest.credit, "bokselskap.no"
    assert_includes manifest.credit, "Det norske språk- og litteraturselskap"
    assert_equal BASE, manifest.upstream_url
  end

  def test_the_lane_paces_one_request_in_five_seconds_and_takes_the_cone_in_three_slices
    spec = ADAPTER::EDITION_CRAWL
    assert_in_delta 5.0, spec.delay, 0.001, "the host cut a one-a-second fetch off after 47 zips"
    assert_equal 200, spec.slice, "a slice is about 20 minutes at that pace"
    assert_equal 3, spec.schedule.slices_per_phase, "three slices take the 484-zip census"
    assert_predicate spec.schedule, :suspended?, "the host blocked the first real fetch; no start applies"
    assert_equal %w[denied no-html timeout-stuck server-error], spec.class_names
  end

  def test_the_catalogue_slug_for_a_zip_is_exact_else_the_one_slug_extending_it
    entries = %w[arne koren1810hele kvinder kvinderbrev].to_h do |slug|
      [slug, ADAPTER::Entry.new(slug: slug, title: nil, author: nil, year: nil, genres: [], period: nil,
                                publisher: nil, series: nil)]
    end
    assert_equal "arne", ADAPTER.catalogue_entry_for("arne", entries).slug
    assert_equal "koren1810hele", ADAPTER.catalogue_entry_for("koren1810", entries).slug,
                 "the one census mismatch: zip koren1810 is the catalogue's koren1810hele"
    assert_nil ADAPTER.catalogue_entry_for("kvind", entries), "two candidates — no guess"
    assert_nil ADAPTER.catalogue_entry_for("brand", entries)
  end

  # The download page's missale.zip and breviarium.zip are the Nidaros
  # liturgical books (catalogue /boker/missale, /boker/breviarium) — Latin,
  # not the nor every other edition carries.
  def test_the_two_nidaros_liturgical_books_are_latin_every_other_edition_nor
    assert_equal "lat", ADAPTER.edition_language("missale")
    assert_equal "lat", ADAPTER.edition_language("breviarium")
    SAMPLES.each { |slug| assert_equal "nor", ADAPTER.edition_language(slug) }
  end

  # --- census --------------------------------------------------------------------

  def test_the_download_page_lists_the_html_zips_in_its_own_order
    downloads = ADAPTER.downloads(File.read(catalog("nedlastingsside.html")))
    assert_equal %w[arne haugtussa brand kransen bylov], downloads.map(&:slug)
    arne = downloads.first
    assert_equal ["Bjørnstjerne Bjørnson", "Arne"], [arne.author, arne.title]
    assert_equal({ "epub" => 1, "mobi" => 1, "pdf" => 1 },
                 ADAPTER.twin_counts(File.read(catalog("nedlastingsside.html"))),
                 "the format twins are counted, never fetched")
  end

  def test_the_catalogue_reads_the_editions_and_counts_the_letter_rows
    entries, letters = ADAPTER.catalogue(File.read(catalog("boker.html")))
    assert_equal SAMPLES, entries.keys.sort
    assert_equal 1, letters, "a single letter row (korenbrevhjem/brev29) — the rejected grain"
    arne = entries.fetch("arne")
    assert_equal ["Arne", "Bjørnstjerne Bjørnson", 1859, ["Romaner"], "Nasjonalromantikk", "bokselskap.no"],
                 [arne.title, arne.author, arne.year, arne.genres, arne.period, arne.publisher]
    bylov = entries.fetch("bylov")
    assert_nil bylov.author, "the medieval law names no author"
    assert_equal [1276, "NB kilder", "Nasjonalbiblioteket"], [bylov.year, bylov.series, bylov.publisher]
  end

  def test_genre_spellings_fold_to_the_filters_own_labels
    doc = Nokogiri::HTML(File.read(catalog("boker.html")))
    labels = ADAPTER.genre_labels(doc)
    assert_equal "Dagbøker/memoarer", ADAPTER.genre_label("dagbøker", labels)
    assert_equal "Dagbøker/memoarer", ADAPTER.genre_label("Dagbøker/memoarer", labels)
    assert_equal "Salmer/sanger", ADAPTER.genre_label("salmer_sang", labels)
    assert_equal "Romaner", ADAPTER.genre_label(" romaner", labels)
    assert_equal "Historiske kildetekster", ADAPTER.genre_label("Historiske kildetekster", labels),
                 "a label outside the filter rides as written"
  end

  # --- discover --------------------------------------------------------------------

  def test_discover_yields_the_zips_and_skips_the_rejected_grains_by_rule
    refs = adapter.discover(conformance_workdir).to_a
    assert_equal SAMPLES.map { |slug| "#{URN}#{slug}" }, refs.map(&:id)
    skips = adapter.discovery_skips(conformance_workdir)
    assert_equal 2, skips.skipped_by_rule, "the EPUB twin + the online-reader page"
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.include?("arne.epub") && n.include?("skipped by rule") })
    assert(skips.notes.any? { |n| n.include?("arne-tittelside.html") && n.include?("skipped by rule") })
  end

  def test_a_stray_file_is_unrecognized_loudly
    staged do |dir|
      File.write(File.join(dir, "notes.txt"), "x")
      File.write(File.join(dir, "editions", "arne.txt"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert(skips.notes.any? { |n| n.include?("notes.txt") })
      assert(skips.notes.any? { |n| n.include?("editions/arne.txt") })
    end
  end

  def test_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(dir).to_a
      assert_nil adapter.census(dir)
    end
  end

  # --- parse -------------------------------------------------------------------------

  def test_a_novel_mints_one_passage_per_paragraph_verse_line_and_heading
    doc = document("arne")
    assert_equal "nor", doc.language
    assert_equal "Arne", doc.title
    assert_equal 636, doc.size, "16 chapter headings + 322 paragraphs + 298 lines of the inserted songs"
    first = doc.first
    assert_equal ["#{URN}arne:2.1", "Første kapitel.", { "division" => "Første kapitel.", "type" => "head" }],
                 [first.urn, first.text, first.annotations]
    assert doc.to_a[1].text.start_with?("DER var et dypt stup nede mellem to fjell;"),
           "division 1 is the contents list (it mints nothing); the text opens division 2"
    assert_equal(298, doc.count { |p| p.annotations["type"] == "verse" })
    refute(doc.any? { |p| p.text.include?("er lastet ned gratis") }, "the closing credit is furniture")
  end

  def test_the_novel_carries_the_catalogues_axes
    meta = document("arne").metadata
    assert_equal({ "not_before" => 1859, "not_after" => 1859, "raw" => "1859" }, meta["date"])
    assert_equal "Bjørnstjerne Bjørnson", meta["author"]
    assert_equal ["Romaner"], meta["genres"]
    assert_equal "Nasjonalromantikk", meta["period"]
    assert_equal "bokselskap.no", meta["publisher"]
    assert_equal "#{BASE}/boker/arne", meta["source_url"]
    assert_match(/Samlede Digter-Verker, standardutg\. i 9 bind/, meta["edition_statement"])
    assert_equal 1, meta["images"], "the author portrait member, counted and never read"
    assert_nil meta["apparatus"]
    assert_equal({ "genre" => { "values" => ["Romaner"] }, "author" => { "values" => ["Bjørnstjerne Bjørnson"] },
                   "publisher" => { "value" => "bokselskap.no" }, "period" => { "value" => "Nasjonalromantikk" } },
                 meta["facets"])
  end

  def test_a_play_carries_speakers_and_stage_directions
    doc = document("brand")
    assert_equal 167, doc.size
    assert_equal "Et dramatisk Digt", doc.metadata["subtitle"]
    line = passage(doc, "Hej, Fremmedkarl, far ej saa fort!")
    assert_equal({ "division" => "FØRSTE HANDLING.", "speaker" => "Bonden", "type" => "verse" }, line.annotations)
    stage = passage(doc, "(raaber efter Brand).")
    assert_equal({ "division" => "FØRSTE HANDLING.", "speaker" => "Bonden", "type" => "stage" }, stage.annotations)
    assert_equal "#{URN}brand:4.5", stage.urn
    cast = doc.select { |p| p.annotations["type"] == "cast" }
    assert_equal 21, cast.size
    assert_equal "Brand.", cast.first.text
  end

  def test_a_broken_verse_line_stays_one_passage
    doc = document("haugtussa")
    assert_equal 3428, doc.count { |p| p.annotations["type"] == "verse" }, "every div.verseLine, once"
    line = passage(doc, "der fær du inn-aat kryla og prøva, um du maa Lindring faa.")
    assert_equal "verse", line.annotations["type"]
    assert_equal "Til deg, du Hei og bleike Myr", doc.first.text,
                 "the prologue's loose stanzas are a division of their own"
    assert_equal "#{URN}haugtussa:2.1", doc.first.urn
  end

  def test_a_critical_edition_drops_its_editorial_divisions_and_apparatus_marks
    doc = document("kransen")
    assert_equal 20, doc.size
    refute(doc.any? { |p| p.text.include?("I 2020 er det hundre år") }, "the editors' foreword is not the novel")
    assert_equal ["Forord"], doc.metadata["editorial_divisions"]
    assert doc.metadata["apparatus"]
    opening = passage(doc, doc.find { |p| p.text.start_with?("Ved skiftet") }.text)
    assert opening.text.start_with?("Ved skiftet efter Ivar unge Gjesling paa Sundbu i aaret 1306 kom hans " \
                                    "jordegods i Sil til datteren Ragnfrid og hendes husbond Lavrans"),
           "the k1/k2/k3 commentary markers are deleted from the text"
    refute_match(/\b[kvn]\d+\b/, doc.map(&:text).join(" "), "no apparatus marker survives")
    refute(doc.any? { |p| p.text.include?("Bidragsytere") }, "the closing credits are furniture")
    assert_equal 4, doc.metadata["xml_errors"], "upstream's malformed tail is recovered and counted"
  end

  def test_the_printed_page_is_where_the_passage_starts
    doc = document("kransen")
    pages = doc.select { |p| p.annotations["page"] }.map { |p| [p.text[0, 12], p.annotations["page"]] }
    assert_equal ["Ved skiftet ", "3"], pages.first
    assert_includes pages, ["Lavrans var ", "3"]
    assert_includes pages, ["Men da de fæ", "4"], "a [4] inside the previous paragraph moves the page"
    assert_includes pages, ["Et bueskud n", "8"]
    assert_includes pages, ["Derfor, da d", "10"], "[9] and [10] both fall inside the previous paragraph"
  end

  def test_the_medieval_law_keeps_its_diplomatic_text_verbatim
    doc = document("bylov")
    assert_equal 6, doc.size
    prologue = doc.find { |p| p.text.start_with?("MAGNUS meðr") }
    assert prologue.text.start_with?("MAGNUS meðr guðs mískun Norex konungr sun. hakonar/ konungs."),
           "italic expansions join their words; the transcription's line-end slashes stay"
    assert_equal ["INTRODUKSJON", "division 3"], doc.metadata["editorial_divisions"]
    meta = doc.metadata
    assert_equal({ "not_before" => 1276, "not_after" => 1276, "raw" => "1276" }, meta["date"])
    assert_nil meta["author"]
    assert_equal({ "value" => "NB kilder" }, meta.dig("facets", "series"))
    assert_equal ["Kildetekster"], meta["genres"]
  end

  def test_a_catalogue_year_of_zero_falls_back_to_the_title_page_date
    staged do |dir|
      path = File.join(dir, "catalog", "boker.html")
      File.write(path, File.read(path).sub('data-utg-ar="1895"', 'data-utg-ar="0"'))
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}haugtussa" }
      assert_nil ref.metadata["year"]
      assert_equal({ "not_before" => 1895, "not_after" => 1895, "raw" => "1895" }, adapter.parse(ref).metadata["date"])
    end
  end

  def test_a_zip_without_its_census_still_parses_from_its_own_title_page
    staged do |dir|
      FileUtils.rm_rf(File.join(dir, "catalog"))
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}brand" }
      doc = adapter.parse(ref)
      assert_equal "Brand", doc.title
      assert_equal "Henrik Ibsen", doc.metadata["author"]
      assert(adapter.discovery_skips(dir).notes.any? { |n| n.include?("the census was never fetched") })
    end
  end

  def test_a_damaged_zip_is_a_parse_error
    staged do |dir|
      File.write(File.join(dir, "editions", "arne.zip"), "not a zip")
      ref = adapter.discover(dir).find { |r| r.id == "#{URN}arne" }
      assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    end
  end

  # --- fetch (WebMock, no network) -----------------------------------------------------

  def test_fetch_censuses_then_takes_the_zips_and_ledgers_the_refusals
    Dir.mktmpdir do |dir|
      stub_census
      stub_zip("arne")
      stub_zip("brand")
      stub_zip("bylov")
      stub_request(:get, "#{ZIPS}/haugtussa.zip").to_return(status: 404, body: "Not Found")
      stub_request(:get, "#{ZIPS}/kransen.zip").to_return(status: 200, body: "<html>maintenance</html>")
      report = adapter.fetch(dir)
      %w[arne brand bylov].each { |slug| assert File.file?(File.join(dir, "editions", "#{slug}.zip")), slug }
      %w[boker.html nedlastingsside.html].each { |name| assert File.file?(File.join(dir, "catalog", name)), name }
      ledger = JSON.parse(File.read(File.join(dir, ".bokselskap-crawl.json")))
      assert_equal %w[haugtussa kransen], ledger["denied"], "a 404 and a body that is not a zip"
      assert_match(/census 5 html zips \(\+ 1 epub, 1 mobi, 1 pdf twins, never fetched\)/, report.notes)
      assert_match(/catalogue 5 editions \+ 1 letter rows/, report.notes)
      assert_match(/census 5 = held 3 .* reconciles/, report.notes)
      assert_equal 3, adapter.discover(dir).count
    end
  end

  def test_a_second_fetch_asks_only_for_what_is_missing
    Dir.mktmpdir do |dir|
      stub_census
      SAMPLES.each { |slug| stub_zip(slug) }
      adapter(only: %w[arne]).fetch(dir)
      assert_requested :get, "#{ZIPS}/arne.zip", times: 1
      assert_not_requested :get, "#{ZIPS}/brand.zip"
      adapter.fetch(dir)
      assert_requested :get, "#{ZIPS}/arne.zip", times: 1
      assert_requested :get, "#{ZIPS}/brand.zip", times: 1
      assert_equal SAMPLES.size, adapter.discover(dir).count
    end
  end

  # The crawl-list hook the trickle runner calls before its first slice:
  # a never-synced tree gets the two census pages (no zip); a held census
  # is left to the syncs.
  def test_the_crawl_list_hook_fetches_the_census_only_when_none_is_held
    Dir.mktmpdir do |dir|
      assert Nabu::PacedCrawl.seeds_census?(adapter)
      assert adapter.paced_crawls(dir).values.all?(&:universe_empty?), "a never-synced tree holds no list"
      stub_census
      lines = []
      note = adapter.ensure_crawl_census!(dir, progress: ->(line) { lines << line })
      assert_match(/\Acensus 5 html zips/, note)
      assert_match(%r{bokselskap census: #{BASE}/hjelp_om/nedlastingsside}, lines.join)
      refute adapter.paced_crawls(dir).values.any?(&:universe_empty?), "the crawl now has its list"
      assert_nil adapter.ensure_crawl_census!(dir), "a held census is not fetched again"
      assert_requested :get, "#{BASE}/hjelp_om/nedlastingsside", times: 1
      assert_requested :get, "#{BASE}/boker", times: 1
      refute File.exist?(File.join(dir, "editions")), "the hook fetches no zip"
    end
  end

  def test_a_download_page_listing_no_zip_aborts_before_anything_lands
    Dir.mktmpdir do |dir|
      require_fixtures!
      stub_request(:get, "#{BASE}/hjelp_om/nedlastingsside")
        .to_return(status: 200, body: File.read(catalog("boker.html")))
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/lists no html zip/, error.message)
      refute File.exist?(File.join(dir, "catalog"))
    end
  end

  def test_a_download_page_far_shorter_than_the_held_one_aborts
    staged do |dir|
      page = File.read(catalog("nedlastingsside.html"))
      short = page.gsub(%r{<li>[^\n]*tekster/html/(?:brand|kransen|bylov)\.zip[^\n]*</li>\n}, "")
      stub_request(:get, "#{BASE}/hjelp_om/nedlastingsside").to_return(status: 200, body: short)
      error = assert_raises(Nabu::FetchError) { adapter.fetch(dir) }
      assert_match(/lists 2 html zips against 5 held/, error.message)
      assert_equal page, File.read(File.join(dir, "catalog", "nedlastingsside.html")), "the held page stays"
    end
  end

  def test_an_upstream_outage_aborts_the_slice_unledgered
    Dir.mktmpdir do |dir|
      stub_census
      stub_request(:get, %r{#{Regexp.escape(ZIPS)}/}).to_return(status: 503, body: "down")
      error = assert_raises(Nabu::FetchError) { adapter(timeout_backoff: 0).fetch(dir) }
      assert_match(/upstream outage/, error.message)
      ledger = JSON.parse(File.read(File.join(dir, ".bokselskap-crawl.json")))
      assert_empty ledger["server-error"].to_a
    end
  end

  # --- idempotency + registry ------------------------------------------------------------

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Bokselskap", adapter_class: "Nabu::Adapters::Bokselskap",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source)
                               .load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal 5, first.added
    assert_equal 0, first.errored
    counts = [catalog[:documents].count, catalog[:passages].count]
    assert_equal [5, 636 + 167 + 6 + 3804 + 20], counts
    revisions = catalog[:documents].select_hash(:urn, :revision)
    Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: conformance_workdir, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end

  def test_registry_resolves_bokselskap_unwired_and_grant_gated
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[SLUG]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    refute entry.wired, "wired only after the verified first sync"
    assert entry.grant_required?, "a granted source arms the sync-time grant gate"
    assert entry.index_deferred?, "~1.3M passages: the index runs once after the load"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (the permission forbids republishing — bytes live in local/fixtures/, " \
         "never in git)"
  end

  def catalog(name)
    require_fixtures!
    File.join(FIXTURES, "catalog", name)
  end

  # A scratch copy of the canonical fixture tree.
  def staged
    require_fixtures!
    Dir.mktmpdir("bokselskap-test") do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  def stub_census
    stub_request(:get, "#{BASE}/hjelp_om/nedlastingsside")
      .to_return(status: 200, body: File.read(catalog("nedlastingsside.html")))
    stub_request(:get, "#{BASE}/boker").to_return(status: 200, body: File.read(catalog("boker.html")))
  end

  def stub_zip(slug)
    require_fixtures!
    stub_request(:get, "#{ZIPS}/#{slug}.zip")
      .to_return(status: 200, body: File.binread(File.join(FIXTURES, "editions", "#{slug}.zip")))
  end
end
