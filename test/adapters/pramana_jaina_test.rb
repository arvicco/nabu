# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::PramanaJaina: the Śvetāmbara Jain canon as Muni
# Dīparatnasāgara keyed it, read from Pramāṇa's Markdown pages
# (indike.org/pramana/<path>?format=md). Fixtures: the census (the two
# section pages and their sub-sections), six works complete — the
# Aṇuttarovavāiyadasāo (a page cut inside a sub-chapter: the chapter read
# again, then a passage range), the Rāyapaseṇaijja (labelled Sanskrit, the
# text Ardhamāgadhī; ten continuation ranges), the Pupphacūliāo and the
# Vīratthava (one page each), the Jīyakappa (Māhārāṣṭrī verse) and the
# Ohanijjutti (a work page with no text of its own; 1,165 gāthās over six
# ranges) — the Samavāyaṃga's work page alone (a work not yet complete),
# and a recension page (a rejected grain).
#
# The bytes are shown by permission for research use (no redistribution):
# gitignored local/fixtures/pramana-jaina/ (README: retrieval + re-cut
# recipe); every data-bearing case SKIPs when absent — StrictSkips fails it
# on this box.
class PramanaJainaTest < Minitest::Test
  include AdapterConformance
  include PacedCrawlUnservedWiring
  include StoreTestDB

  SLUG = "pramana-jaina"
  FIXTURES = Nabu::TestSupport.local_fixtures(SLUG)
  ADAPTER = Nabu::Adapters::PramanaJaina
  PARSER = Nabu::Adapters::PramanaPageParser
  ANGA9 = "urn:nabu:pramana-jaina:sveta.anga.9"
  UPANGA2 = "urn:nabu:pramana-jaina:sveta.upanga.2"
  UPANGA11 = "urn:nabu:pramana-jaina:sveta.upanga.11"
  CHEDA5 = "urn:nabu:pramana-jaina:sveta.cheda.5"
  MULA5 = "urn:nabu:pramana-jaina:sveta.mula.5"
  VIRATTHAVA = "urn:nabu:pramana-jaina:painna.viratthava"

  def adapter(**) = ADAPTER.new(sleeper: ->(_) {}, **)
  def conformance_adapter = ADAPTER.new

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def conformance_expected_source_id = SLUG

  # The unserved law over the lane's real engine (PacedCrawlUnservedWiring);
  # it needs no fixture bytes.
  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:page_path, dir, id) }]
  end

  def test_manifest_is_research_private_with_the_permission_quoted
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "Shown with the permission of Muni Dīparatnasāgara and the Jain eLibrary " \
                                      "(granted 2026-10-18), text unaltered"
    assert_includes manifest.credit, "Dīparatnasāgara"
    assert_equal "pramana-md", manifest.parser_family
  end

  def test_every_held_work_page_carries_the_permission_line
    %w[in.jaina.sveta.anga.9 in.jaina.sveta.upanga.2 in.jaina.sveta.mula.5 in.jaina.painna.viratthava].each do |id|
      assert ADAPTER.granted?(page(id)), "#{id} carries the permission line"
    end
  end

  def test_the_census_starts_from_the_two_section_pages
    require_fixtures!
    census = adapter.census(FIXTURES)
    assert_equal "in.jaina.sveta", census.ids.first
    assert_includes census.ids, "in.jaina.sveta.anga"
    assert_includes census.ids, "in.jaina.painna.dasapainna"
    refute_includes census.ids, "in.jaina.sveta.other", "a sub-section with nothing readable is not read"
    refute(census.ids.any? { |id| id.start_with?("in.jaina.diga") }, "the Digambara section is outside the permission")
  end

  # The listed works, each with its verdict: 38 the canon's own (the
  # fixture holds 7 of their pages), 13 held from their own sources, the
  # partly digitised ones never asked.
  def test_the_census_counts_every_listed_work
    require_fixtures!
    census = adapter.census(FIXTURES)
    by_status = census.works.group_by { |work| work[:status] }.transform_values(&:size)
    assert_equal 13, by_status.fetch(:held_elsewhere)
    assert_equal 7, by_status.fetch(:taken)
    assert_equal 39 - 7, by_status.fetch(:unread), "38 canon works and Lalitavistara, their pages not in the fixture"
    assert_equal 11, census.listed.fetch("partly digitised")
    refute_includes census.ids, "in.jaina.sveta.anga.1", "a work held elsewhere is never asked"
  end

  def test_discover_yields_the_complete_works_in_census_order
    require_fixtures!
    assert_equal [ANGA9, UPANGA2, UPANGA11, CHEDA5, MULA5, VIRATTHAVA], adapter.discover(FIXTURES).map(&:id)
  end

  def test_a_work_not_yet_read_through_is_not_yielded
    require_fixtures!
    assert page("in.jaina.sveta.anga.4"), "the Samavāyaṃga's work page is held"
    refute_includes adapter.discover(FIXTURES).map(&:id), "urn:nabu:pramana-jaina:sveta.anga.4"
    # Its page showed Samavāyas 1–11 (11 holds one passage, as its "1 part"
    # says): the rest is read chapter by chapter.
    assert_equal %w[in.jaina.sveta.anga.4 in.jaina.sveta.anga.4.12 in.jaina.sveta.anga.4.13],
                 adapter.work_pages(FIXTURES, "in.jaina.sveta.anga.4").first(3)
  end

  def test_skips_name_the_works_held_elsewhere_and_the_rejected_grain
    require_fixtures!
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
    assert_equal 13 + 11 + 1, skips.skipped_by_rule
    assert_includes skips.notes, "in.jaina.painna.isibhasiyaim: held from its own source: gretil-legacy " \
                                 "(isibhasu.htm, Schubring's edition)"
    assert(skips.notes.any? { |note| note.start_with?("rejected grain: rejected/in.jaina.sveta.anga.4*") })
  end

  # -- the page reader ------------------------------------------------------

  def test_a_work_page_reads_its_fields_contents_and_cut
    work = page("in.jaina.sveta.anga.9")
    assert_equal "Anuttarovavaiyadasao (Aṇuttarovavāiyadasāo)", work.title
    assert_equal "100 BCE – 466 CE", work.field("Date")
    assert_equal "13 passages, 2,937 words", work.field("Extent")
    assert_equal %w[in.jaina.sveta.anga.9.1 in.jaina.sveta.anga.9.2 in.jaina.sveta.anga.9.3], work.children.map(&:path)
    assert_equal [:parts], work.children.map(&:kind).uniq
    assert_equal({ shown: 10, total: 20 }, work.truncation)
    assert_equal 10, work.passages.size
  end

  def test_translations_are_never_text_and_escapes_are_read
    work = page("in.jaina.sveta.upanga.11")
    text = work.passages.flat_map(&:lines).join("\n")
    refute_match(/Jambu Swami|Bothara|machine translation/, text, "the quoted translations are dropped")
    assert_equal ["siri-hiri-dhii-kitti, buddhi-lacchī ya hoi boddhavvā |",
                  "ilādevī surādevī, rasadevī gaṃdhadevī ya ||"],
                 work.passages[1].lines
    assert_equal "[binding]", PARSER.unescape("\\[binding\\]")
  end

  # -- what a page cut short needs next ---------------------------------------

  def test_a_work_page_with_no_text_reads_its_chapters
    assert_equal ["in.jaina.sveta.mula.5.1"], ADAPTER.continuations(page("in.jaina.sveta.mula.5"))
  end

  # The chapter lists its own ranges ("1–100 — 100 passages"); the cut fell
  # in its own run of gāthās: the rest of the run as one open range, and
  # each range page continued by its own bounds.
  def test_a_cut_in_a_run_continues_as_one_open_range
    assert_equal ["in.jaina.sveta.mula.5.1.198-99999"], ADAPTER.continuations(page("in.jaina.sveta.mula.5.1"))
    assert_equal ["in.jaina.sveta.mula.5.1.389-99999"],
                 ADAPTER.continuations(page("in.jaina.sveta.mula.5.1.198-99999"))
    assert_empty ADAPTER.continuations(page("in.jaina.sveta.mula.5.1.976-99999")), "the last range is whole"
  end

  # The work page's cut fell inside Varga 3's first sub-chapter: Varga 3 is
  # read again from its start; its own cut fell directly in Adhyayana 1.
  def test_a_cut_below_a_chapter_reads_the_chapter_again
    assert_equal ["in.jaina.sveta.anga.9.3"], ADAPTER.continuations(page("in.jaina.sveta.anga.9"))
    assert_equal ["in.jaina.sveta.anga.9.3.1.11-99999", "in.jaina.sveta.anga.9.3.2"],
                 ADAPTER.continuations(page("in.jaina.sveta.anga.9.3"))
  end

  def test_a_cut_directly_in_a_chapter_continues_its_passages
    assert_equal ["in.jaina.sveta.upanga.2.1.16-99999", "in.jaina.sveta.upanga.2.2"],
                 ADAPTER.continuations(page("in.jaina.sveta.upanga.2"))
    assert_empty ADAPTER.continuations(page("in.jaina.sveta.upanga.11")), "a whole page needs nothing"
  end

  def test_runs_of_single_passages_are_asked_as_one_range
    kid = ->(path) { PARSER::Child.new(label: path, path: path, kind: :passage, count: 1) }
    kids = %w[x.1.4 x.1.5 x.1.6].map(&kid)
    assert_equal ["x.1.4-6"], ADAPTER.compress(kids, own: "x.1")
    assert_equal ["x.1.4", "x.1.5-6"], ADAPTER.compress(kids, own: "x.1.4-6"), "never the page itself again"
    chapters = %w[x.2 x.3].map { |path| PARSER::Child.new(label: path, path: path, kind: :parts, count: 3) }
    assert_equal %w[x.2 x.3], ADAPTER.compress(chapters, own: "x"), "chapters are read page by page"
  end

  # -- documents -----------------------------------------------------------

  # Every fixture work yields exactly the passages its page counts.
  def test_every_complete_work_yields_its_upstream_passage_count
    require_fixtures!
    adapter.discover(FIXTURES).each do |ref|
      document = adapter.parse(ref)
      assert_equal document.metadata.fetch("passages_expected"), document.passages.size, ref.id
    end
  end

  def test_anuttarovavaiyadasao_reads_across_its_four_pages
    document = parse(ANGA9)
    assert_equal "pka-Latn", document.language
    assert_equal "Aṇuttarovavāiyadasāo", document.title
    first = document.passages.first
    assert_equal "#{ANGA9}:1.1.1", first.urn
    assert_match(/\Ateṇaṃ kāleṇaṃ teṇaṃ samaeṇaṃ rāyagihe nayare\| ajjasuhammassa samosaraṇaṃ\|/, first.text)
    assert_equal({ "label" => "1.1.1", "section" => ["Varga 1: jāli, mayāli, uvayāli ādi", "Adhyayana 1–10"] },
                 first.annotations)
    assert_equal %W[#{ANGA9}:3.1.11 #{ANGA9}:3.1.12 #{ANGA9}:3.2.13], document.passages.last(3).map(&:urn)
    assert_equal ["Varga 3: dhanya, sunakṣatra, ṛṣidāsa, pellaka, rāmaputra...", "Adhyayana 2–10"],
                 document.passages.last.annotations.fetch("section")
  end

  def test_anuttarovavaiyadasao_metadata_mines_the_work_page
    meta = parse(ANGA9).metadata
    assert_equal({ "not_before" => -100, "not_after" => 466, "class" => "composition", "raw" => "100 BCE – 466 CE" },
                 meta.fetch("date"))
    assert_equal ["Sudharman"], meta.fetch("author")
    assert_equal "Aṅga", meta.fetch("category")
    assert_equal "अणुत्तरोववाइयदसाओ · Ten Lectures on Those Reborn in the Highest Heavens", meta.fetch("names")
    assert_includes meta.fetch("source"), ADAPTER::GRANT_MARK
    assert_equal 13, meta.fetch("passages_expected")
    refute meta.key?("gaps")
  end

  # The site labels the Rāyapaseṇaijja Sanskrit; its text is the
  # Ardhamāgadhī mūla.
  def test_a_work_labelled_sanskrit_is_read_as_ardhamagadhi
    document = parse(UPANGA2)
    assert_equal "Sanskrit", document.metadata.fetch("language_label")
    assert_equal "pka-Latn", document.language
    assert_match(/\Ateṇaṃ kāleṇaṃ teṇaṃ samaeṇaṃ āmalakappā nāmaṃ nayarī hotthā/, document.passages.first.text)
    assert_equal 85, document.passages.size
    assert_equal "Upāṅga", document.metadata.fetch("category")
  end

  def test_maharastri_verse_keeps_its_half_lines
    document = parse(CHEDA5)
    assert_equal "pmh-Latn", document.language
    assert_equal "kaya-pavayaṇa-ppaṇāmo vocchaṃ pacchittadānaṃ-saṃkhevaṃ |\njīyavvavahāra-gaya jīyassa " \
                 "visohaṇaṃ paramaṃ ||", document.passages.first.text
    assert_equal ["Jinabhadragaṇi Kṣamāśramaṇa"], document.metadata.fetch("author")
    assert_equal({ "not_before" => 550, "not_after" => 625, "class" => "composition", "raw" => "550–625 CE" },
                 document.metadata.fetch("date"))
  end

  def test_ohanijjutti_reads_all_its_gathas_in_order
    document = parse(MULA5)
    assert_equal 1165, document.passages.size
    assert_equal (1..1165).map { |n| "#{MULA5}:1.#{n}" }, document.passages.map(&:urn)
    assert_equal "Mūlasūtra", document.metadata.fetch("category")
  end

  def test_dates_read_as_signed_years_without_a_year_zero
    date = ->(text) { ADAPTER.date(text)&.values_at("not_before", "not_after") }
    assert_equal [-300, 300], date.call("300 BCE – 300 CE")
    assert_equal [1, 466], date.call("0–466 CE"), "no year 0: the lower bound 0 is 1 CE"
    assert_equal [-200, -1], date.call("200 BCE – 0 CE"), "…the upper bound 0 is 1 BCE"
    assert_equal [450, 450], date.call("450 CE")
    assert_equal [-557, -527], date.call("557–527 BCE")
    assert_nil date.call("Kali era 3101")
  end

  def test_an_unknown_language_label_quarantines
    work = page("in.jaina.sveta.mula.5")
    renamed = work.with(fields: work.fields.merge("Language" => "Apabhraṃśa"))
    assert_raises(Nabu::ParseError) { adapter.send(:language_for, renamed) }
  end

  def test_load_twice_is_idempotent
    require_fixtures!
    db = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Pramāṇa Jain canon", adapter_class: ADAPTER.name,
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [6, 0], [first.added, first.errored]
    passages = db[:passages].count
    assert_equal 13 + 85 + 3 + 103 + 1165 + 43, passages
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 6, second.skipped
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  # --- fetch (no network) --------------------------------------------------

  # A first sync reads the census (the section pages and every listed
  # work's page), then a slice of the pages those name; the list grows as
  # pages land.
  def test_fetch_reads_the_census_then_the_pages_it_names
    stub_site(fallback: true)
    Dir.mktmpdir do |dir|
      crawler = adapter(delay: 0, slice: 2)
      report = crawler.fetch(dir)
      assert_match(/census: 48 section and work page\(s\) fetched/, report.notes)
      assert File.file?(File.join(dir, "pages", "in.jaina.sveta.anga.9.md"))
      assert File.file?(File.join(dir, "pages", "in.jaina.sveta.cheda.1.kalpasutra.md"))
      held = Dir.children(File.join(dir, "pages")).size
      assert_equal 48 + 2, held, "then one slice of two"
      crawler.fetch(dir)
      assert_equal held + 2, Dir.children(File.join(dir, "pages")).size, "a held census is not read again"
      assert_not_requested :get, page_url("in.jaina.sveta.anga.1") # held elsewhere: never asked
    end
  end

  # A section page that is not the page asked for stops the sync: the
  # census cannot be read.
  def test_a_section_page_that_is_not_the_page_asked_for_stops_the_sync
    stub_site(body_for: ->(_) { "<html><h1>Server Error</h1></html>" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { adapter(delay: 0, slice: 1).fetch(dir) }
      assert_match(/the section page in.jaina.sveta was not served \(denied\)/, error.message)
      refute Dir.exist?(File.join(dir, "pages"))
    end
  end

  # A page inside the read that is not the page asked for is ledgered
  # denied, not stored.
  def test_a_text_page_that_is_not_the_page_asked_for_is_denied_not_stored
    require_fixtures!
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "pages"))
      %w[in.jaina.sveta in.jaina.painna].each do |id|
        FileUtils.cp(File.join(FIXTURES, "pages", "#{id}.md"), File.join(dir, "pages"))
      end
      # the held section pages still answer (the block rule's re-probe): a
      # refusal of one page, not of the site
      stub_site(body_for: ->(id) { id.count(".") > 2 ? "<html>Busy</html>" : fixture("pages", "#{id}.md") })
      adapter(delay: 0, slice: 1).fetch(dir)
      ledger = JSON.parse(File.read(File.join(dir, ADAPTER::LEDGER_FILE)))
      assert_equal 1, ledger.fetch("denied").size
      assert_equal 2, Dir.children(File.join(dir, "pages")).size
    end
  end

  def test_a_429_stops_the_sync_cleanly
    stub_request(:get, %r{\Ahttps://indike\.org/pramana/}).to_return(status: 429)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { adapter(delay: 0, slice: 3).fetch(dir) }
      assert_match(/429/, error.message)
      refute Dir.exist?(File.join(dir, "pages"))
    end
  end

  def test_the_api_is_never_asked
    stub_site(fallback: true)
    Dir.mktmpdir { |dir| adapter(delay: 0, slice: 5).fetch(dir) }
    assert_not_requested :get, %r{indike\.org/pramana/api/}
  end

  # A crawl of a never-synced tree fetches its census itself: the nine
  # section pages and the 39 listed works' own pages (the fixture lacks
  # most work pages: the stub answers them as pages with no text).
  def test_the_crawl_list_hook_fetches_the_census_once
    stub_site(fallback: true)
    Dir.mktmpdir do |dir|
      crawler = adapter(delay: 0)
      assert Nabu::PacedCrawl.seeds_census?(crawler)
      assert_equal "census: 48 section and work page(s) fetched", crawler.ensure_crawl_census!(dir)
      assert_nil crawler.ensure_crawl_census!(dir), "a held census is not fetched again"
      assert_requested :get, page_url("in.jaina.sveta"), times: 1
      assert_requested :get, page_url("in.jaina.sveta.anga.9"), times: 1
      assert_not_requested :get, page_url("in.jaina.sveta.anga.9.3")
    end
  end

  # The wider sample parses the works its pages belong to, complete or not.
  def test_sample_refs_name_the_works_of_fresh_pages
    require_fixtures!
    fresh = [File.join(FIXTURES, "pages", "in.jaina.sveta.anga.4.md"),
             File.join(FIXTURES, "pages", "in.jaina.sveta.mula.5.1.389-99999.md")]
    refs = adapter.sample_refs(FIXTURES, fresh)
    assert_equal %w[urn:nabu:pramana-jaina:sveta.anga.4 urn:nabu:pramana-jaina:sveta.mula.5], refs.map(&:id).sort
    partial = adapter.parse(refs.find { |ref| ref.id.end_with?("anga.4") })
    assert_equal 19, partial.passages.size, "the Samavāyaṃga's first page alone"
    assert_operator partial.metadata.fetch("gaps").size, :>, 80
  end

  def test_the_source_waits_unwired_for_its_first_read
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))[SLUG]
    refute entry.wired
  end

  def test_the_schedule_and_delay_are_declared
    assert_in_delta 3.0, ADAPTER::PAGE_CRAWL.delay
    assert_equal :per_phase, ADAPTER::PAGE_CRAWL.schedule.cadence
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (shown by permission for research use — bytes live in local/fixtures/, " \
         "never in git)"
  end

  def fixture(*parts)
    require_fixtures!
    File.read(File.join(FIXTURES, *parts), encoding: "UTF-8")
  end

  def page(id) = PARSER.new.parse(fixture("pages", "#{id}.md"), expected_path: id)

  def parse(urn)
    require_fixtures!
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn } or flunk("no fixture ref #{urn}")
    adapter.parse(ref)
  end

  def page_url(id) = format(ADAPTER::PAGE_URL, id)

  # The site from the fixture tree: each page answers its held bytes (or
  # +body_for+'s), a page the fixture lacks answers 404.
  def stub_site(body_for: nil, fallback: false)
    require_fixtures!
    stub_request(:get, %r{\Ahttps://indike\.org/pramana/}).to_return do |request|
      id = request.uri.path.delete_prefix("/pramana/")
      path = File.join(FIXTURES, "pages", "#{id}.md")
      if body_for then { status: 200, body: body_for.call(id) }
      elsif File.file?(path) then { status: 200, body: File.binread(path) }
      elsif fallback then { status: 200, body: "<!-- Pramāṇa, a library of Indian primary sources · #{PARSER::BASE}#{id} -->" }
      else { status: 404, body: "Not found" }
      end
    end
  end
end
