# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::Bardic: the Bardic Poetry Database (bardic.celt.dias.ie;
# Katharine Simms, Trinity College Dublin, with the texts of the TCD
# Bardic Poetry project; Dublin Institute for Advanced Studies) — a
# catalogue of 1,965 Classical Irish poems, each page with its period,
# area, class, poet, patron, manuscripts, prints, metre and motifs, and
# for most poems the text. Fixtures: the index (the census), the about
# page (the licence), the search form (a rejected grain), poems 1 (an
# acephalous edited poem), 252 (a manuscript transcription with marked
# expansions), 776 (a stanza numbered twice) and 1035 (a record with no
# text).
#
# The bytes are research-private (no redistribution): gitignored
# local/fixtures/bardic/ (README: retrieval + re-cut recipe); every
# data-bearing case SKIPs when absent — StrictSkips fails it on this box.
class BardicTest < Minitest::Test
  include AdapterConformance
  include PacedCrawlUnservedWiring
  include StoreTestDB

  SLUG = "bardic"
  FIXTURES = Nabu::TestSupport.local_fixtures(SLUG)
  ADAPTER = Nabu::Adapters::Bardic
  PARSER = Nabu::Adapters::BardicPageParser
  POEM1 = "urn:nabu:bardic:1"
  POEM252 = "urn:nabu:bardic:252"
  POEM776 = "urn:nabu:bardic:776"
  POEM1035 = "urn:nabu:bardic:1035"

  def adapter(**) = ADAPTER.new(**)
  def conformance_adapter = ADAPTER.new

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def conformance_expected_source_id = SLUG

  # A catalogue record without text is held, marked text_layer none.
  def conformance_metadata_only?(document) = document.metadata["text_layer"] == "none"

  # The unserved law over the lane's real engine (PacedCrawlUnservedWiring);
  # it needs no fixture bytes.
  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:poem_path, dir, id) }]
  end

  def test_manifest_is_research_private_with_the_about_page_quoted
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "We are grateful to various publishers for permission to make these " \
                                      "texts available here"
    assert_includes manifest.credit, "Simms"
    assert_equal "bardic-html", manifest.parser_family
  end

  def test_the_licence_is_quoted_from_the_held_about_page
    assert_includes fixture("map", "about.html"), "We are grateful to\nvarious publishers for permission"
  end

  def test_the_census_reads_1965_poems_from_the_index
    ids = ADAPTER.census_ids(fixture("map", "index.html"))
    assert_equal 1965, ids.size, "the index says \"1965 results\""
    assert_equal %w[1 2 3], ids.first(3), "numeric order"
    assert_equal "2008", ids.last
    assert_equal ids.uniq, ids
  end

  def test_discover_yields_every_held_poem_in_numeric_order
    require_fixtures!
    assert_equal [POEM1, POEM252, POEM776, POEM1035], adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_search_form_is_a_rejected_grain_skipped_by_rule
    require_fixtures!
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
    assert_equal 1, skips.skipped_by_rule
    assert(skips.notes.any? { |note| note.start_with?("rejected grain: map/search.html") })
  end

  # The parser's code tables are the search form's own option lists.
  def test_the_code_tables_are_the_search_forms_vocabularies
    form = Nokogiri::HTML(fixture("map", "search.html"))
    options = lambda do |name|
      form.css("select[name=#{name}] option").to_h { |o| [o["value"], o.text.gsub(/\s+/, " ").strip] }
                                             .reject { |value, _| value.empty? }
    end
    assert_equal options.call("classes"), PARSER::CLASSES
    assert_equal options.call("metervar"), PARSER::METRES
    assert_equal options.call("period_min"), PARSER::PERIODS
    assert_equal options.call("areas"), PARSER::AREAS
  end

  def test_period_codes_read_as_thirds_of_a_century
    assert_equal [1466, 1500], PARSER.period_years("12"), "(53) Late 15th C"
    assert_equal [1500, 1533], PARSER.period_years("13"), "(61) Early 16th C"
    assert_equal [1633, 1666], PARSER.period_years("17"), "(72) Mid 17th C"
    assert_equal [nil, 1133], PARSER.period_years("1"), "(21) 12th C and earlier: open below"
    assert_equal [1700, 1733], PARSER.period_years("19"), "(81) Early 18th C"
    assert_nil PARSER.period_years("20")
  end

  # The name lists of real pages (the 2026-12-26 sample): 581, 387, 1424.
  def test_names_pair_only_where_the_lists_say_how
    compose = ->(christian, surnames) { PARSER.compose_names(christian, surnames) }
    assert_equal ["Maoilín MacBruaideadha", "Tadhg MacBruaideadha"],
                 compose.call(%w[Maoilín Tadhg], %w[MacBruaideadha MacBruaideadha])
    assert_nil compose.call(%w[Muiris Fearfeasa], ["Ó’n Cháinte", "FitzGerald"]),
               "two surnames beside two names: the lists are not aligned upstream"
    assert_nil compose.call(["Identified only by Surname", "Donnchadh"], ["O hIfearnáin", "Ó Dálaigh"])
    assert_equal ["O hIfearnáin"], compose.call(["Identified only by Surname"], ["O hIfearnáin"])
    assert_equal ["Gormlaith"], compose.call(["Gormlaith"], [])
  end

  def test_poem_1_stanzas_join_their_lines
    document = parse(POEM1)
    assert_equal "ghc", document.language
    assert_equal "-ch tigerna/creite ar teach na togharma(aceph) $ POR xxxv", document.title
    assert_equal 8, document.passages.size
    first = document.passages.first
    assert_equal "#{POEM1}:1", first.urn
    assert_equal ". . . . . . . . . . ch thighearna / creite ar teach na togharma; / ní díol ar teagh " \
                 "tighearna / acht meadh ríogh nó rodhamhna.", first.text
    assert_equal({ "stanza" => "1", "lines" => 4 }, first.annotations)
    assert_equal "#{POEM1}:8", document.passages.last.urn
  end

  def test_poem_1_metadata_mines_the_catalogue
    meta = parse(POEM1).metadata
    assert_equal "1", meta.fetch("poem")
    assert_equal({ "not_before" => 1466, "not_after" => 1533, "class" => "composition",
                   "raw" => "15th ult.; 16th early (certainty 2)" }, meta.fetch("date"))
    assert_equal ["(53) Late 15th C", "(61) Early 16th C"], meta.fetch("period")
    assert_equal ["Ulster"], meta.fetch("place")
    assert_equal ["Ulster"], meta.fetch("areas")
    assert_equal "(10) Eulogy to lay patron", meta.fetch("class")
    assert_equal ["eulogy mp"], meta.fetch("classes")
    assert_equal ["(14) Casbhairdne"], meta.fetch("metre")
    assert_equal ["Cearbhall Ó Dálaigh"], meta.fetch("poet")
    assert_equal ["Pilib O Raghallaigh", "Domhnall O Raghallaigh"], meta.fetch("patron")
    assert_equal({ "christian" => ["Pilib", "Domhnall mac Briain"], "surname" => ["O Raighilligh"] },
                 meta.fetch("patron_as_entered"))
    assert_equal ["NLS Adv. 72/1/30 early 16th c."], meta.fetch("manuscripts")
    assert_equal ["text Carney Poems O’R, no. xxxv"], meta.fetch("prints")
    assert_equal ["Patron’s generosity to poets", "Patron’s prowess in battle", "Historical comparisons"],
                 meta.fetch("motifs")
    assert_equal "Short: short 8qq", meta.fetch("length")
    assert_equal "2", meta.fetch("certainty")
    assert_equal ["-ch thighearna / creite ar teach na togharma",
                  "[Carney, James: Poems on the O’Reillys, Dublin, 1950, poem 35]"], meta.fetch("text_preamble")
    refute meta.key?("text_layer")
  end

  def test_poem_252_reads_through_the_marked_expansions
    document = parse(POEM252)
    assert_equal 2, document.passages.size
    assert_equal "Ar ndibirt Ghaoideal greadh n-úr / ní saoilter sedh inar ndán / tug ar bhfine as féaghui[n] " \
                 "fhua(i)r / deana[i]mh duan ar bhfighe bhfal.", document.passages.first.text
    meta = document.metadata
    assert_equal ["Lochlainn Ó Dálaigh"], meta.fetch("poet")
    assert_equal({ "not_before" => 1600, "not_after" => 1633, "class" => "composition",
                   "raw" => "17th early (certainty 5)" }, meta.fetch("date"))
    refute meta.key?("place"), "no area named"
    assert_equal "(49) On the decay of poetry / in defence of poetry", meta.fetch("class")
    assert_includes meta.fetch("text_preamble"), "[TCD 1346 (H.4.4), 169]"
  end

  def test_a_stanza_number_given_twice_keeps_both
    document = parse(POEM776)
    urns = document.passages.map(&:urn)
    assert_includes urns, "#{POEM776}:24"
    assert_includes urns, "#{POEM776}:24#2"
    assert_equal urns.uniq, urns
    assert_match(/\A\(a\) Canaid éanlaith/, document.passages.find { |p| p.urn.end_with?(":24#2") }.text)
    assert_equal ["Tadhg Ó hUiginn"], document.metadata.fetch("poet")
    assert_equal ["Tomás Mág Uidhir"], document.metadata.fetch("patron")
  end

  def test_a_record_without_text_is_held_as_metadata_only
    document = parse(POEM1035)
    assert_empty document.passages
    meta = document.metadata
    assert_equal "none", meta.fetch("text_layer")
    assert_equal "(2) Religious", meta.fetch("class")
    refute meta.key?("date"), "no period given"
    assert_equal ["Donnchadh Ó Dálaigh"], meta.fetch("poet")
    assert_equal 4, meta.fetch("manuscripts").size
  end

  def test_load_twice_is_idempotent
    require_fixtures!
    db = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "Bardic Poetry Database", adapter_class: ADAPTER.name,
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [4, 0], [first.added, first.errored]
    passages = db[:passages].count
    assert_equal 8 + 2 + 39, passages
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 4, second.skipped
    assert_equal passages, db[:passages].count
  ensure
    db&.disconnect
  end

  # --- fetch (no network) --------------------------------------------------

  def test_fetch_reads_index_and_about_then_the_poems_it_names
    stub_site
    Dir.mktmpdir do |dir|
      report = adapter(delay: 0, slice: 2).fetch(dir)
      assert File.file?(File.join(dir, "map", "index.html"))
      assert File.file?(File.join(dir, "map", "about.html"))
      assert_equal %w[1.html 2.html], Dir.children(File.join(dir, "poems")).sort
      assert_match(/index: 1965 poem\(s\)/, report.notes)
      refute_requested :get, "#{ADAPTER::BASE_URL}/"
    end
  end

  def test_a_page_that_is_not_a_poem_is_denied_not_stored
    stub_site(poem_body: "<html><h1>Server Error</h1></html>")
    Dir.mktmpdir do |dir|
      adapter(delay: 0, slice: 1).fetch(dir)
      refute Dir.exist?(File.join(dir, "poems"))
      ledger = JSON.parse(File.read(File.join(dir, ADAPTER::LEDGER_FILE)))
      assert_equal ["1"], ledger.fetch("denied")
    end
  end

  def test_a_429_stops_the_slice_cleanly
    stub_site
    stub_request(:get, %r{/poem/\d+\z}).to_return(status: 429)
    Dir.mktmpdir do |dir|
      report = adapter(delay: 0, slice: 3).fetch(dir)
      assert_match(/429/, report.notes)
      refute Dir.exist?(File.join(dir, "poems"))
    end
  end

  # A crawl of a never-synced tree fetches its own list (one GET), so a
  # crawl start never needs a sync first.
  def test_the_crawl_list_hook_fetches_the_index_once
    stub_site
    Dir.mktmpdir do |dir|
      crawler = adapter(delay: 0)
      assert Nabu::PacedCrawl.seeds_census?(crawler)
      assert crawler.paced_crawls(dir).values.all?(&:universe_empty?)
      assert_equal "index: 1965 poem(s)", crawler.ensure_crawl_census!(dir)
      refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
      assert_nil crawler.ensure_crawl_census!(dir), "a held index is not fetched again"
      assert_requested :get, ADAPTER::INDEX_URL, times: 1
      refute Dir.exist?(File.join(dir, "poems")), "the hook fetches no poem"
    end
  end

  def test_the_schedule_and_delay_are_declared
    assert_in_delta 5.0, ADAPTER::POEM_CRAWL.delay
    assert_equal :per_phase, ADAPTER::POEM_CRAWL.schedule.cadence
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

  def parse(urn)
    require_fixtures!
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn } or flunk("no fixture ref #{urn}")
    adapter.parse(ref)
  end

  # The site from the fixture tree: the index, the about page, and every
  # /poem/<id> answering poem 1's page (or +poem_body+).
  def stub_site(poem_body: nil)
    require_fixtures!
    stub_request(:get, ADAPTER::INDEX_URL).to_return(status: 200, body: fixture("map", "index.html"))
    stub_request(:get, ADAPTER::ABOUT_URL).to_return(status: 200, body: fixture("map", "about.html"))
    page = fixture("poems", "1.html")
    stub_request(:get, %r{/poem/\d+\z}).to_return do |request|
      id = request.uri.path[/\d+\z/]
      { status: 200, body: poem_body || page.sub("Poem 1:", "Poem #{id}:") }
    end
  end
end
