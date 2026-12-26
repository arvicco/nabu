# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::Gutorglyn: Gwaith Guto'r Glyn (gutorglyn.net, the Centre
# for Advanced Welsh and Celtic Studies, 2013) — the complete edited poems
# of a fifteenth-century poet and the poems answering him, one page per
# poem with the edited text, a Modern Welsh paraphrase, an English
# translation and notes. Fixtures: the title list (the census) and two
# whole poem pages — 3, a cywydd of 74 lines, and 46a, seven englynion by
# Ieuan ap Tudur Penllyn.
class GutorglynTest < Minitest::Test
  include AdapterConformance
  include PacedCrawlUnservedWiring
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("gutorglyn")
  POEM3 = "urn:nabu:gutorglyn:003"
  POEM46A = "urn:nabu:gutorglyn:046a"

  def adapter(**) = Nabu::Adapters::Gutorglyn.new(**)
  def conformance_adapter = Nabu::Adapters::Gutorglyn.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "gutorglyn"

  # The unserved law over the lane's real engine (PacedCrawlUnservedWiring).
  def pcu_lane(dir)
    lane = adapter
    [lane.paced_crawls(dir).values.first, ->(id) { lane.send(:poem_path, dir, id) }]
  end

  def test_manifest_is_research_private_with_the_footer_quoted
    manifest = adapter.manifest
    assert_equal "gutorglyn", manifest.id
    assert_equal "research_private", manifest.license_class
    assert_match(/© ?2013 Canolfan Uwchefrydiau Cymreig a Cheltaidd/, manifest.license)
    assert_equal "gutorglyn-html", manifest.parser_family
  end

  def test_discover_yields_the_poem_pages_sorted
    assert_equal [POEM3, POEM46A], adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_title_list_is_census_not_a_stray
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
  end

  def test_the_census_reads_135_poems_from_the_title_list
    ids = Nabu::Adapters::Gutorglyn.census_ids(File.read(File.join(FIXTURES, "map", "title-list.html")))
    assert_equal 135, ids.size, "136 links: 126 numbered, 9 lettered, and a bare link back to poem 1"
    assert_equal %w[001 002 003], ids.first(3)
    assert_includes ids, "046a"
    assert_equal "126", ids.last
  end

  def test_poem_3_lines_carry_translation_paraphrase_and_names
    document = adapter.parse(ref_for(POEM3))
    assert_equal "wlm", document.language
    assert_equal "3 – Moliant i Fathau Goch o Faelor", document.title
    assert_equal 74, document.passages.size
    first, second = document.passages.first(2)
    assert_equal "#{POEM3}:1", first.urn
    assert_equal "Pan sonier i’n amser ni", first.text
    assert_equal "When there’s talk in our time", first.annotations.fetch("translation")
    assert_equal "Pan sonnir yn ein hoes ni", first.annotations.fetch("paraphrase")
    assert_equal [{ "value" => "Normandi",
                    "ref" => "https://www.gutorglyn.net/gutorglyn/get-name/?placeID=ln09" }],
                 second.annotations.fetch("places")
    refute second.annotations.key?("persons")
    assert_equal "Mathau Goch", document.passages[2].annotations.fetch("persons").first.fetch("value")
    assert_equal "#{POEM3}:74", document.passages.last.urn
  end

  def test_poem_3_metadata_mines_the_notes
    meta = adapter.parse(ref_for(POEM3)).metadata
    assert_equal "3", meta.fetch("poem")
    assert_equal "3 – In praise of Matthew Gough of Maelor", meta.fetch("title_en")
    assert_equal({ "not_before" => 1432, "not_after" => 1441, "class" => "composition",
                   "raw" => "This poem was composed after Matthew’s captivity in 1432 or 1434, " \
                            "or in 1441 when Guto was a soldier in France." }, meta.fetch("date"))
    assert_equal "Cywydd, 74 lines. Cynghanedd: croes 45% (33 lines), traws 23% (17 lines), " \
                 "sain 28% (21 lines), llusg 4% (3 line).", meta.fetch("metre")
    assert_equal "GGl poem III and Salisbury 2006: 13–15.", meta.fetch("previous_editions")
    assert_equal "cywydd", meta.fetch("metre_form")
  end

  def test_poem_46a_is_an_englyn_sequence_dated_by_its_note
    document = adapter.parse(ref_for(POEM46A))
    assert_equal 28, document.passages.size
    assert_equal "Fy nhad oedd gachiad, guchiau – tylluan,", document.passages.first.text
    meta = document.metadata
    assert_equal "46a", meta.fetch("poem")
    assert_equal "EUU", meta.fetch("metre_form")
    assert_equal [1465, 1485], meta.fetch("date").values_at("not_before", "not_after")
    assert_equal "Allt-y-gwinau", document.passages[5].annotations.fetch("places").first.fetch("value")
  end

  def test_date_years_read_from_the_note
    years = ->(note) { Nabu::Adapters::GutorglynPageParser.year_envelope(note) }
    assert_equal [1440, 1450], years.call("c.1440–50, before the war")
    assert_equal [1461, 1461], years.call("Probably 1461.")
    assert_nil years.call("Uncertain; see the notes.")
    assert_nil years.call("A copy of 1590 survives."), "years outside the fifteenth century are no date"
  end

  def test_load_twice_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "gutorglyn", name: "Gwaith Guto'r Glyn",
                                        adapter_class: "Nabu::Adapters::Gutorglyn",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 2, first.added
    assert_equal 0, first.errored
    assert_equal 102, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 2, second.skipped
    assert_equal 102, db[:passages].count
  ensure
    db&.disconnect
  end

  # --- fetch: the title list, then the paced poem lane (no network) ----------

  def test_fetch_reads_the_title_list_then_the_poems_it_names
    title_list = File.read(File.join(FIXTURES, "map", "title-list.html"))
    poem = File.read(File.join(FIXTURES, "poems", "003.html"))
    stub_request(:get, Nabu::Adapters::Gutorglyn::TITLE_LIST_URL).to_return(status: 200, body: title_list)
    stub_request(:get, %r{gutorglyn/poem/\?poem-selection=}).to_return(status: 200, body: poem)
    Dir.mktmpdir do |dir|
      report = adapter(delay: 0, slice: 2).fetch(dir)
      assert File.file?(File.join(dir, "map", "title-list.html"))
      assert_equal %w[001.html 002.html], Dir.children(File.join(dir, "poems")).sort
      assert_match(/census/, report.notes)
    end
  end

  def test_a_page_without_the_edited_text_is_denied_not_stored
    stub_request(:get, Nabu::Adapters::Gutorglyn::TITLE_LIST_URL)
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "map", "title-list.html")))
    stub_request(:get, %r{gutorglyn/poem/\?poem-selection=}).to_return(status: 200, body: "<html>error</html>")
    Dir.mktmpdir do |dir|
      adapter(delay: 0, slice: 1).fetch(dir)
      refute Dir.exist?(File.join(dir, "poems")) && !Dir.empty?(File.join(dir, "poems"))
      ledger = JSON.parse(File.read(File.join(dir, Nabu::Adapters::Gutorglyn::LEDGER_FILE)))
      assert_equal ["001"], ledger.fetch("denied")
    end
  end

  # A crawl of a never-synced tree fetches its own list (one GET), so a
  # crawl start never needs a sync first.
  def test_the_crawl_list_hook_fetches_the_title_list_once
    stub_request(:get, Nabu::Adapters::Gutorglyn::TITLE_LIST_URL)
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "map", "title-list.html")))
    Dir.mktmpdir do |dir|
      crawler = adapter(delay: 0)
      assert Nabu::PacedCrawl.seeds_census?(crawler)
      assert crawler.paced_crawls(dir).values.all?(&:universe_empty?)
      assert_equal "title list: 135 poem(s)", crawler.ensure_crawl_census!(dir)
      refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
      assert_nil crawler.ensure_crawl_census!(dir), "a held list is not fetched again"
      assert_requested :get, Nabu::Adapters::Gutorglyn::TITLE_LIST_URL, times: 1
      refute Dir.exist?(File.join(dir, "poems")), "the hook fetches no poem"
    end
  end

  def test_the_schedule_is_declared
    schedule = Nabu::Adapters::Gutorglyn::POEM_CRAWL.schedule
    assert_equal :per_phase, schedule.cadence
  end

  private

  def ref_for(urn)
    adapter.discover(FIXTURES).find { |ref| ref.id == urn } || flunk("no fixture ref #{urn}")
  end
end
