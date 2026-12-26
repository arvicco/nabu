# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::Rhyddiaith: Welsh Prose 1300–1425 (Rhyddiaith Gymraeg
# 1300–1425, Cardiff University, 2013) — diplomatic transcriptions of the
# Middle Welsh prose manuscripts, one page at a time. Fixtures: the index
# (57 manuscripts, Jesus119 the twin of llyfr-ancr), the project page (the
# licence), two WHOLE manuscripts in the crawl's layout — Peniarth 16 part
# i (21 pages: transcribed pages, blank and later-hand pages) and Peniarth
# 47 part i (26 pages) — and Peniarth 4 with three pages (a partial
# manuscript, skipped by rule, whose columns run through the book: 1r,
# 46r with a repeated line id, 79v at columns 451–452).
#
# The bytes are research-private (no redistribution): gitignored
# local/fixtures/rhyddiaith/ (README: retrieval + re-cut recipe); every
# data-bearing case SKIPs when absent — StrictSkips fails it on this box.
class RhyddiaithTest < Minitest::Test
  include AdapterConformance
  include PacedCrawlUnservedWiring
  include StoreTestDB

  SLUG = "rhyddiaith"
  FIXTURES = Nabu::TestSupport.local_fixtures(SLUG)
  ADAPTER = Nabu::Adapters::Rhyddiaith
  PARSER = Nabu::Adapters::RhyddiaithParser
  PEN16I = "urn:nabu:rhyddiaith:Pen16i"
  PEN47I = "urn:nabu:rhyddiaith:Pen47i"

  def adapter(**) = ADAPTER.new(**)
  def conformance_adapter = ADAPTER.new

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def conformance_expected_source_id = SLUG

  # The unserved law over the lane's real engine (PacedCrawlUnservedWiring):
  # page ids of twelve manuscripts.
  def pcu_ids = (101..112).map { |n| "page:ms#{n}:1r" }

  def pcu_lane(dir)
    lane = adapter
    path = lambda do |id|
      _kind, manuscript, label = id.split(":", 3)
      lane.send(:page_path, dir, manuscript, label)
    end
    [lane.paced_crawls(dir).values.first, path]
  end

  def test_manifest_is_research_private_with_the_terms_quoted
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "non-commercial research and educational purposes in print form"
    assert_includes manifest.credit, "Luft"
  end

  def test_the_index_lists_57_manuscripts_under_huws_bands
    manuscripts = PARSER.manuscripts(fixture("map", "manuscripts.html"))
    assert_equal 57, manuscripts.size
    first = manuscripts.first
    assert_equal ["Pen16i", "NLW MS. Peniarth 16 part i"], [first.id, first.label]
    assert_equal "c.1275–c.1325 (saec. xiii/xiv)", first.band
    assert_includes manuscripts.map(&:id), "Jesus119"
  end

  def test_band_years
    assert_equal [1275, 1325], PARSER.band_years("c.1275–c.1325 (saec. xiii/xiv)")
    assert_equal [1325, 1375], PARSER.band_years("c.1350 (saec. xivmed)")
    assert_nil PARSER.band_years(nil)
  end

  def test_the_licence_is_quoted_from_the_held_project_page
    assert_includes fixture("map", "project.html"),
                    "data may be\n    duplicated for non-commercial research and educational purposes in print form"
  end

  def test_discover_yields_the_complete_manuscripts_only
    require_fixtures!
    assert_equal [PEN16I, PEN47I], adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_twin_and_the_partial_manuscript_skip_by_rule
    require_fixtures!
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
    assert_equal 3, skips.skipped_by_rule, "the twin, the partial Pen4, the texts.php specimen"
    assert(skips.notes.any? { |note| note.include?("Jesus119") && note.include?("llyfr-ancr") })
    assert(skips.notes.any? { |note| note.start_with?("partial: Pen4") })
    assert(skips.notes.any? { |note| note.start_with?("rejected grain: map/texts.html") })
  end

  def test_pen16i_lines_keep_page_line_and_the_diplomatic_text
    document = parse(PEN16I)
    assert_equal "wlm", document.language
    assert_equal "NLW MS. Peniarth 16 part i", document.title
    line = document.passages.find { |passage| passage.urn == "#{PEN16I}:7v:2" }
    assert_equal "yn|y odef y hanuot o|e pechaỽt. peth bynnac o|da a ̷", line.text
    assert_equal({ "page" => "7v", "line" => 2 }, line.annotations)
    latin = document.passages.find { |passage| passage.urn == "#{PEN16I}:7v:10" }
    assert_equal "honno. Panem nostrum cotidianum da nobis hodie. Sef", latin.text
  end

  def test_text_starts_and_sic_ride_the_line
    passages = parse(PEN16I).passages
    starts = passages.select { |passage| passage.annotations.key?("text_starts") }
    assert_equal 3, starts.size, "the home page lists three texts"
    sic = passages.find { |passage| passage.annotations["sic"]&.include?("beth") }
    refute_nil sic
    refute_includes sic.text, "*"
  end

  def test_pen16i_metadata_mines_the_axes
    meta = parse(PEN16I).metadata
    assert_equal({ "not_before" => 1275, "not_after" => 1325, "raw" => "c.1275–c.1325 (saec. xiii/xiv)" },
                 meta.fetch("date"))
    assert_equal "Religious", meta.fetch("genre")
    assert_equal [3326, 21, 21], meta.values_at("words", "pages", "pages_held")
    assert_equal "Pen16i", meta.fetch("manuscript")
    assert_equal "NLW MS. Peniarth 16 part i", meta.fetch("shelfmark")
    assert_equal({ "settlement" => "Aberystwyth, Wales", "repository" => "National Library of Wales",
                   "idno" => "Peniarth 16 part i" }, meta.slice("settlement", "repository", "idno"))
    assert_equal({ "later" => 4, "blank" => 4 }, meta.fetch("untranscribed_pages").values.tally)
  end

  # The letter rule in isolation: a manuscript whose columns count on each
  # page (1 and 2) cites a column by its letter on the page (5ra, 5rb).
  # The line is Pen4's (its columns run through the book, so its parse
  # takes the running form — the test below); the rule is the same line.
  def test_per_page_columns_carry_the_column_letter
    page = PARSER.page(fixture("manuscripts", "Pen4", "pages", "1r.html"))
    assert_equal({ 1 => 38, 2 => 38 }, page.lines.map(&:column).tally)
    assert_equal "llathreit ac eu clusteu ẏn", page.lines[38].text
    document_line = adapter.send(:passage, Nabu::Document.new(urn: "urn:nabu:rhyddiaith:Pen4", language: "wlm",
                                                              canonical_path: "x"), page.lines[38], running: false)
    assert_equal "urn:nabu:rhyddiaith:Pen4:1rb:1", document_line.urn
    assert_equal({ "page" => "1r", "column" => 2, "line" => 1 }, document_line.annotations)
  end

  def test_running_columns_are_read_off_the_whole_manuscript
    pen4 = %w[1r 79v].flat_map { |label| PARSER.page(fixture("manuscripts", "Pen4", "pages", "#{label}.html")).lines }
    assert ADAPTER.running_columns?(pen4), "Pen4 numbers its columns through the book (79v carries 451, 452)"
    first_page_only = PARSER.page(fixture("manuscripts", "Pen4", "pages", "1r.html")).lines
    refute ADAPTER.running_columns?(first_page_only), "columns 1 and 2 alone read as columns on the page"
    pen16i = parse(PEN16I)
    refute(pen16i.passages.any? { |passage| passage.annotations.key?("column") }, "a one-column manuscript")
  end

  # Peniarth 4 (the White Book of Rhydderch, part 2) numbers its columns
  # through the whole book, as the White Book is cited; Culhwch ac Olwen
  # begins at column 452. The site cites the line "p79v:452:1" (page,
  # column, line): the passage URN carries the same three.
  def test_a_running_column_page_cites_page_column_and_line
    document = adapter.parse(pen4_ref)
    culhwch = document.passages.find { |passage| passage.annotations["text_starts"] == ["Culhwch ac Olwen"] }
    refute_nil culhwch
    assert_equal "urn:nabu:rhyddiaith:Pen4:79v:452:1", culhwch.urn
    assert_equal({ "page" => "79v", "column" => 452, "line" => 1 }, culhwch.annotations.except("text_starts"))
    assert_includes culhwch.text, "lẏd mab kẏledon wledic"
    first = document.passages.first
    assert_equal "urn:nabu:rhyddiaith:Pen4:1r:1:1", first.urn, "every columned page of the book takes the running form"
    urns = document.passages.map(&:urn)
    assert_equal urns.uniq.size, urns.size
  end

  # Upstream sometimes gives two lines of a page the same id — Pen4 46r
  # tags its column 181's fortieth line "l30" a second time. The number
  # stays upstream's; the repeat is marked by its occurrence on the page.
  def test_a_repeated_line_id_is_marked_by_its_occurrence
    passages = adapter.parse(pen4_ref).passages
    first = passages.find { |passage| passage.urn == "urn:nabu:rhyddiaith:Pen4:46r:181:30" }
    repeat = passages.find { |passage| passage.urn == "urn:nabu:rhyddiaith:Pen4:46r:181:30.2" }
    assert_includes first.text, "haỽs disgỽẏl arnei"
    assert_includes repeat.text, "gỽregis o rudeur"
    assert_equal({ "page" => "46r", "column" => 181, "line" => 30, "line_repeat" => 2 }, repeat.annotations)
    refute first.annotations.key?("line_repeat")
  end

  # An error while one manuscript's passages are built is that
  # manuscript's ParseError (quarantined by the loader), never an error
  # that ends the load.
  def test_a_value_error_while_building_a_manuscript_is_its_parse_error
    broken = Class.new(ADAPTER) do
      private

      def passage(*, **) = raise(RangeError, "256 out of char range")
    end
    error = assert_raises(Nabu::ParseError) { broken.new.parse(pen4_ref) }
    assert_match(/Pen4.*RangeError: 256 out of char range/, error.message)
  end

  def test_one_manuscripts_value_error_quarantines_it_and_the_load_goes_on
    require_fixtures!
    broken = Class.new(ADAPTER) do
      private

      def passage(document, line, **)
        raise RangeError, "256 out of char range" if document.urn.end_with?(":Pen16i")

        super
      end
    end
    db = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Welsh Prose 1300–1425", adapter_class: ADAPTER.name,
                                        license_class: "research_private")
    report = Nabu::Store::Loader.new(db: db, source: source).load_from(broken.new, workdir: FIXTURES)
    assert_equal [1, 1], [report.added, report.errored]
  ensure
    db&.disconnect
  end

  # The wider sample's hook: the manuscripts a sample's fresh pages belong
  # to, complete or not, built as the load builds them.
  def test_sample_refs_name_the_manuscripts_of_the_fresh_pages
    require_fixtures!
    fresh = [File.join(FIXTURES, "manuscripts", "Pen4", "pages", "79v.html")]
    refs = adapter.sample_refs(FIXTURES, fresh)
    assert_equal ["urn:nabu:rhyddiaith:Pen4"], refs.map(&:id)
    assert(adapter.parse(refs.first).passages.any? { |passage| passage.urn.end_with?(":79v:452:1") })
  end

  def test_load_twice_is_idempotent
    require_fixtures!
    db = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Welsh Prose 1300–1425", adapter_class: ADAPTER.name,
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [2, 0], [first.added, first.errored]
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 2, second.skipped
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  # --- fetch (no network) --------------------------------------------------

  def test_fetch_reads_index_then_home_tei_and_every_page_of_a_manuscript
    stub_site
    Dir.mktmpdir do |dir|
      report = adapter(delay: 0, manuscripts: ["Pen16i"]).fetch(dir)
      assert_equal 21, Dir.children(File.join(dir, "manuscripts", "Pen16i", "pages")).size
      assert File.file?(File.join(dir, "manuscripts", "Pen16i", "tei-header.html"))
      assert_match(%r{index lists 57 manuscript\(s\): 1 crawled, 1 twin\(s\) skipped by rule; 1/1 complete},
                   report.notes)
      assert_equal [PEN16I], adapter.discover(dir).map(&:id)
      refute_requested :get, /ms=Jesus119/
    end
  end

  def test_the_crawl_list_hook_seeds_every_page_list
    stub_site
    Dir.mktmpdir do |dir|
      note = adapter(delay: 0, manuscripts: %w[Pen16i Pen47i]).ensure_crawl_census!(dir)
      assert_equal "index: 57 manuscript(s); page lists: 2/2 manuscript(s) seeded", note
      diagnosis = adapter(delay: 0, manuscripts: %w[Pen16i Pen47i]).page_crawl(dir).diagnose
      assert_equal [2 + 2 + 21 + 26, 2, 49], [diagnosis.census, diagnosis.held_count, diagnosis.remaining_count],
                   "the list names every page once the first pages are held: priced from it"
      assert_nil adapter(delay: 0, manuscripts: %w[Pen16i Pen47i]).ensure_crawl_census!(dir), "a seeded tree"
    end
  end

  def test_a_404_page_is_ledgered_and_completes_its_manuscript
    stub_site(missing: "3r")
    Dir.mktmpdir do |dir|
      adapter(delay: 0, manuscripts: ["Pen16i"]).fetch(dir)
      ledger = JSON.parse(File.read(File.join(dir, ADAPTER::LEDGER_FILE)))
      assert_equal ["page:Pen16i:3r"], ledger.fetch("denied")
      assert_equal [PEN16I], adapter.discover(dir).map(&:id)
    end
  end

  def test_a_wrong_shape_answer_is_not_stored
    stub_site
    stub_request(:get, /tei-header\.php/).to_return(status: 200, body: "<html>maintenance</html>")
    Dir.mktmpdir do |dir|
      adapter(delay: 0, slice: 3, manuscripts: ["Pen16i"]).fetch(dir)
      refute File.file?(File.join(dir, "manuscripts", "Pen16i", "tei-header.html"))
      ledger = JSON.parse(File.read(File.join(dir, ADAPTER::LEDGER_FILE)))
      assert_equal ["tei:Pen16i"], ledger.fetch("not-reading")
    end
  end

  def test_a_429_stops_the_slice_cleanly
    stub_site
    stub_request(:get, /ms-page\.php/).to_return(status: 429)
    Dir.mktmpdir do |dir|
      report = adapter(delay: 0, manuscripts: ["Pen16i"]).fetch(dir)
      assert_match(/429/, report.notes)
      refute Dir.exist?(File.join(dir, "manuscripts", "Pen16i", "pages"))
    end
  end

  def test_the_schedule_is_declared_at_the_robots_delay
    assert_in_delta 10.0, ADAPTER::PAGE_CRAWL.delay
    assert_equal :per_phase, ADAPTER::PAGE_CRAWL.schedule.cadence
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (research-private — bytes live in local/fixtures/, never in git)"
  end

  def fixture(*parts)
    require_fixtures!
    File.read(File.join(FIXTURES, *parts), encoding: "UTF-8")
  end

  # Pen4 is partial in the fixtures (skipped by discovery): its ref built
  # as discovery builds one, to parse the pages held.
  def pen4_ref
    require_fixtures!
    Nabu::DocumentRef.new(source_id: SLUG, id: "urn:nabu:rhyddiaith:Pen4",
                          path: File.expand_path(File.join(FIXTURES, "manuscripts", "Pen4", "home.html")),
                          metadata: { "manuscript" => "Pen4" })
  end

  def parse(urn)
    require_fixtures!
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn } or flunk("no fixture ref #{urn}")
    adapter.parse(ref)
  end

  # The site from the fixture tree: index, project page, each held
  # manuscript's home, TEI header and pages (the bare link serves the
  # first page); +missing+ answers 404 for that Pen16i page.
  def stub_site(missing: nil)
    require_fixtures!
    base = ADAPTER::BASE_URL
    stub_request(:get, ADAPTER::INDEX_URL).to_return(status: 200, body: fixture("map", "manuscripts.html"))
    stub_request(:get, ADAPTER::PROJECT_URL).to_return(status: 200, body: fixture("map", "project.html"))
    %w[Pen16i Pen47i].each do |id|
      dir = File.join(FIXTURES, "manuscripts", id)
      stub_request(:get, "#{base}/ms-home.php?ms=#{id}").to_return(status: 200,
                                                                   body: File.read(File.join(
                                                                                     dir, "home.html"
                                                                                   )))
      stub_request(:get, "#{base}/tei-header.php?ms=#{id}")
        .to_return(status: 200, body: File.read(File.join(dir, "tei-header.html")))
      pages = Dir[File.join(dir, "pages", "*.html")].to_h { |path| [File.basename(path, ".html"), File.read(path)] }
      first = PARSER.page(pages.values.first).page_list.first
      stub_request(:get, "#{base}/ms-page.php?ms=#{id}").to_return(status: 200, body: pages.fetch(first))
      pages.each do |label, body|
        answer = id == "Pen16i" && label == missing ? { status: 404, body: "" } : { status: 200, body: body }
        stub_request(:get, "#{base}/ms-page.php?ms=#{id}&page=#{label}").to_return(**answer)
      end
    end
  end
end
