# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "support/paced_crawl_conformance"
require "tmpdir"

module Adapters
  # OpenAMPD — the Open Archive of Middle Persian Documents (UC Berkeley,
  # CC BY-NC-SA 4.0 → class nc): one TEI per document over the DTS API,
  # crawled on the paced-crawl rail; the transcription's lines are the
  # passages, the transliteration and the translation ride as layers.
  # Fixtures: four real documents (Berlin 15 German, Berk. 22 French,
  # Tab. 21 English with ranged lines, Qal‘eh Iraj O. 1 undated) and the
  # real first collection page (README).
  class OpenampdTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlConformance

    FIXTURES = Nabu::TestSupport.fixtures("openampd")
    CANONICAL = File.join(FIXTURES, "canonical")
    O = Nabu::Adapters::Openampd
    PAGE = "https://mp.melc.berkeley.edu/exist/apps/OpenAMPD/api/dts/collections?id=documents&page=%d"
    DOC = %r{\Ahttps://mp\.melc\.berkeley\.edu/exist/apps/OpenAMPD/api/dts/document\?id=/db/apps/openampd-data/data/docs/([^/]+)\.xml\z}

    def conformance_adapter = O.new
    def conformance_workdir = CANONICAL
    def conformance_expected_source_id = "openampd"

    def quiet_adapter(slice: O::SLICE) = O.new(delay: 0, slice: slice, timeout_backoff: 0, sleeper: ->(_) {})

    def documents
      @documents ||= conformance_adapter.discover(CANONICAL).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(id) = documents.find { |d| d.urn == "urn:nabu:openampd:#{id}" } || flunk("#{id} missing")

    def line(id, tail) = doc(id).passages.find { |p| p.urn == "urn:nabu:openampd:#{id}:#{tail}" } || flunk(tail)

    def tei(file) = File.read(File.join(CANONICAL, "docs", "#{file}.xml"))

    # The requested document's file stem (WebMock hands the query escaped).
    def file_of(request) = CGI.unescape(request.uri.query.to_s)[%r{/docs/([^/]+)\.xml\z}, 1]

    def test_manifest_records_the_footer_licence_verbatim
      manifest = O.manifest
      assert_equal "nc", manifest.license_class
      assert_includes manifest.license, "OpenAMPD © 2023–2024 CC BY-NC-SA 4.0"
      assert_equal "openampd-tei", manifest.parser_family
    end

    def test_one_document_per_tei_keyed_by_the_openampd_number
      assert_equal %w[urn:nabu:openampd:MP0022 urn:nabu:openampd:MP0415 urn:nabu:openampd:MP1024
                      urn:nabu:openampd:MP5650], documents.map(&:urn).sort
      assert_equal "MP1024 / Tab. 21", doc("MP1024").title
      assert(documents.all? { |d| d.language == "pal" })
    end

    def test_a_line_carries_the_transcription_with_its_transliteration_and_translation
      first = line("MP0415", "1.1")
      assert_equal "Xwarin az ān ī ō bun", first.text
      assert_equal "hwlynˈ MN ẔK Y ʿL bwnˈ", first.annotations["transliteration"]
      assert_equal "Xwarin: Von ihm zur ,,Zentrale“.", first.annotations["translation"]
      assert_equal "de", first.annotations["translation_language"]
      assert_equal 9, doc("MP0415").passages.size
    end

    def test_a_translation_spanning_lines_rides_its_first_line_with_the_span
      eight = line("MP1024", "1.8")
      assert_equal "8-9", eight.annotations["translation_lines"]
      assert eight.annotations["translation"].start_with?("Farroxgušnasp. Thus he kept her")
      assert_nil line("MP1024", "1.9").annotations["translation"]
      assert_equal "en", eight.annotations["translation_language"]
    end

    def test_header_facts_ride_the_document
      meta = doc("MP0415").metadata
      assert_equal({ "not_before" => 699, "not_after" => 699, "raw" => "August 5, 699 CE" }, meta["date"])
      assert_equal "Day Amurdād, Month Hordād, 48 PY", meta["date_pahlavi"]
      assert_equal "Berlin 15", meta["siglum"]
      assert_nil meta["shelfmark"], "upstream's 'None known' is no shelfmark"
      assert_equal ["Dieter Weber"], meta["editors"]
      assert_equal({ "genre" => { "value" => "Receipt" } }, meta["facets"])
      assert_equal "Pahlavi Archive 22", doc("MP0022").metadata["shelfmark"]
      assert_equal "Tabarestān", doc("MP1024").metadata["corpus"]
    end

    def test_an_undated_ostracon_mints_no_date_and_keeps_its_find_site
      meta = doc("MP5650").metadata
      assert_nil meta["date"]
      assert_equal "Qal‘eh Iraj", meta["place"]
      assert_equal "Month Ardwahišt, various days", meta["date_pahlavi"]
    end

    def test_a_document_without_a_transcription_reads_its_transliteration
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "docs"))
        body = tei("MP0415_Berlin15").sub(%r{<div type="transcription".*?</div>}m, "")
        File.write(File.join(dir, "docs", "MP0415_Berlin15.xml"), body)
        adapter = conformance_adapter
        document = adapter.parse(adapter.discover(dir).first)
        assert_equal "hwlynˈ MN ẔK Y ʿL bwnˈ", document.passages.first.text
        assert_equal "transliteration", document.passages.first.annotations["text_layer"]
      end
    end

    # Two held TEIs carry no text line (live, 2026-12-21): MP0424 has the
    # three layers with one empty <lb/> each, MP3258 only a note that no
    # edition was prepared (its layers commented out). They are skipped by
    # rule at discover and counted, never quarantined at every sync.
    def test_a_tei_with_no_text_line_is_skipped_by_rule_and_counted
      refute(conformance_adapter.discover(CANONICAL).any? { |ref| ref.id.match?(/MP0424|MP3258/) })
      skips = conformance_adapter.discovery_skips(CANONICAL)
      assert_equal 2, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      %w[MP0424_Berlin24 MP3258_PPehl247b].each do |file|
        assert(skips.notes.any? { |note| note.start_with?("docs/#{file}.xml: no text line") }, file)
      end
    end

    # -- fetch: the collection walk + the documents lane ---------------------

    def collection_page(total:)
      JSON.parse(File.read(File.join(FIXTURES, "api", "collection-page1.json"))).merge("totalItems" => total)
    end

    # A crawl of a never-synced tree fetches its own list (the collection
    # pages, no document), so a crawl start never needs a sync first.
    def test_the_crawl_list_hook_walks_the_collection_once
      page = stub_request(:get, format(PAGE, 1)).to_return(status: 200, body: JSON.generate(collection_page(total: 10)))
      Dir.mktmpdir do |dir|
        crawler = quiet_adapter
        assert Nabu::PacedCrawl.seeds_census?(crawler)
        assert crawler.paced_crawls(dir).values.all?(&:universe_empty?)
        assert_equal "listing: 10 id(s)", crawler.ensure_crawl_census!(dir)
        refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
        assert_nil crawler.ensure_crawl_census!(dir), "a held list is not fetched again"
        assert_requested page, times: 1
        refute Dir.exist?(File.join(dir, "docs")), "the hook fetches no document"
      end
    end

    def test_fetch_walks_the_collection_then_crawls_the_documents
      stub_request(:get, format(PAGE, 1)).to_return(status: 200, body: JSON.generate(collection_page(total: 10)))
      held = %w[MP0415_Berlin15 MP0022_Berk022 MP1024_Tab21 MP5650_QalehIrajO1]
      stub_request(:get, DOC).to_return do |request|
        file = file_of(request)
        held.include?(file) ? { status: 200, body: tei(file) } : { status: 404, body: "not found" }
      end
      Dir.mktmpdir do |dir|
        report = quiet_adapter.fetch(dir)
        assert_equal held.sort, Dir.children(File.join(dir, "docs")).map { |f| f.delete_suffix(".xml") }.sort
        assert_equal 10, JSON.parse(File.read(File.join(dir, "map", "collection.json")))["ids"].size
        ledger = JSON.parse(File.read(File.join(dir, O::LEDGER_FILE)))
        assert_equal 6, ledger["denied"].size
        refute_nil report.sha
        assert_equal 4, quiet_adapter.discover(dir).count
        assert_empty quiet_adapter.discovery_skips(dir).notes
      end
    end

    def test_a_short_listing_is_refused_as_truncated
      stub_request(:get, format(PAGE, 1)).to_return(status: 200, body: JSON.generate(collection_page(total: 12)))
      empty_page = collection_page(total: 12).merge("member" => [])
      stub_request(:get, format(PAGE, 2)).to_return(status: 200, body: JSON.generate(empty_page))
      Dir.mktmpdir do |dir|
        error = assert_raises(Nabu::FetchError) { quiet_adapter.fetch(dir) }
        assert_match(/TRUNCATED/, error.message)
        refute File.exist?(File.join(dir, "map", "collection.json"))
      end
    end

    def test_the_lane_keeps_its_declared_etiquette
      lane = O::DOCUMENT_CRAWL
      assert_equal ["documents", ".openampd-crawl.json", 2.0, 200],
                   [lane.name, lane.ledger_file, lane.delay, lane.slice]
      assert_equal 1, lane.schedule.slices_per_phase
      Dir.mktmpdir { |dir| assert_equal ["documents"], quiet_adapter.paced_crawls(dir).keys }
    end

    # -- the paced-crawl conformance hooks -----------------------------------

    def write_listing(dir, ids)
      FileUtils.mkdir_p(File.join(dir, "map"))
      File.write(File.join(dir, "map", "collection.json"), JSON.generate({ "totalItems" => ids.size, "ids" => ids }))
    end

    def paced_crawl_engine(dir:, ids:, slice:, script:)
      stub_request(:get, DOC).to_return do |request|
        case script.call(file_of(request))
        when :ok then { status: 200, body: tei("MP0415_Berlin15") }
        when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
        when :empty then { status: 200, body: "<TEI xmlns=\"http://www.tei-c.org/ns/1.0\"><text/></TEI>" }
        when :timeout then raise Net::ReadTimeout
        when :unserved then { status: 500, body: "server error" }
        when :fatal then raise OpenSSL::SSL::SSLError, PacedCrawlDroppedWireLaw::PCD_CERT
        end
      end
      write_listing(dir, ids)
      quiet_adapter(slice: slice).document_crawl(dir)
    end

    def paced_crawl_hold!(dir, id)
      FileUtils.mkdir_p(File.join(dir, "docs"))
      File.write(File.join(dir, "docs", "#{id}.xml"), tei("MP0415_Berlin15"))
    end
  end
end
