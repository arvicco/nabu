# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "support/paced_crawl_conformance"
require "tmpdir"

module Adapters
  # The CAB manuscript transliterations (Corpus Avesticum Berolinense,
  # CC BY-NC-SA 4.0 → class nc): one document per ceremony and manuscript,
  # one passage per block as the manuscript wrote it, crawled on the
  # paced-crawl rail. Fixtures: yasna/0005 and vishtasp/5010 cut to nine
  # stanzas, and two real ceremony listings (README).
  class CabManuscriptsTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlConformance

    FIXTURES = Nabu::TestSupport.fixtures("cab-manuscripts")
    CANONICAL = File.join(FIXTURES, "canonical")
    C = Nabu::Adapters::CabManuscripts
    LISTING = "https://cab.geschkult.fu-berlin.de/exist/apps/cab/modules/get_manuscripts.xql?type=%s"
    MANUSCRIPT = %r{\Ahttps://cab\.geschkult\.fu-berlin\.de/exist/apps/cab/modules/get_manuscripttranslit\.xql\?manuscript=}

    def conformance_adapter = C.new
    def conformance_workdir = CANONICAL
    def conformance_expected_source_id = "cab-manuscripts"

    def quiet_adapter(slice: C::SLICE) = C.new(delay: 0, slice: slice, timeout_backoff: 0, sleeper: ->(_) {})

    def documents
      @documents ||= conformance_adapter.discover(CANONICAL).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(id) = documents.find { |d| d.urn == "urn:nabu:cab-manuscripts:#{id}" } || flunk("#{id} missing")

    def block(id, tail)
      doc(id).passages.find { |p| p.urn == "urn:nabu:cab-manuscripts:#{id}:#{tail}" } || flunk("#{id}:#{tail}")
    end

    def manuscript(path) = File.read(File.join(CANONICAL, "manuscripts", "#{path}.xml"))

    # The requested manuscript id (WebMock hands the query escaped).
    def id_of(request) = CGI.unescape(request.uri.query.to_s).delete_prefix("manuscript=")

    def test_manifest_records_the_nc_notice_verbatim
      manifest = C.manifest
      assert_equal "nc", manifest.license_class
      assert_includes manifest.license, "Corpus Avesticum Berolinense © 2018 by Alberto Cantera is licensed " \
                                        "under Creative Commons Attribution-NonCommercial-ShareAlike 4.0 " \
                                        "International"
      assert_equal "cab-ms", manifest.parser_family
    end

    def test_one_document_per_ceremony_and_manuscript
      assert_equal %w[urn:nabu:cab-manuscripts:vishtasp.5010 urn:nabu:cab-manuscripts:yasna.0005],
                   documents.map(&:urn).sort
      assert_equal "Manuscript 0005 — Yasna (CAB transliteration)", doc("yasna.0005").title
      assert_equal "ave", doc("yasna.0005").language
      assert_equal({ "ceremony" => { "value" => "yasna" } }, doc("yasna.0005").metadata["facets"])
    end

    def test_a_split_word_joins_across_its_line_break
      text = block("yasna.0005", "Y0.6a").text
      assert_includes text, "humatōibiiascā. hīxtōibiiascā."
      assert_equal "1r", block("yasna.0005", "Y0.6a").annotations["folio"]
    end

    def test_the_manuscripts_reading_is_the_text_and_the_correction_rides_beside_it
      variant = block("yasna.0005", "Y0.6c")
      assert variant.text.start_with?("paitirəcā. diiϑə̄.")
      assert_equal ["paitirəcā. → paitirəciiā."], variant.annotations["corrections"]
      assert_equal ["∅ → aṣ̌əmcā."], block("yasna.0005", "Y27.11b").annotations["corrections"]
    end

    def test_the_pahlavi_ritual_instructions_are_their_own_blocks
      nerang = block("yasna.0005", "Y0.5Nerang.a")
      assert_equal "pal", nerang.language
      assert_equal "red", nerang.annotations["rend"]
      assert_equal "2 ḆYN lʾs-1 bgwptn'", nerang.text
      assert_equal "Y0.5", nerang.annotations["stanza"]
    end

    def test_a_lacuna_renders_in_leiden_dots
      assert_includes block("yasna.0005", "Y1.12Nerang.a").text, "[.]"
      assert block("vishtasp.5010", "VytVrS0Intro.a").text.start_with?("[...] ŠM")
    end

    # Pazand (Middle Persian in Avestan letters) keeps upstream's paz — the
    # cab-corpus fold, read as pal/pazand by this source's lect override —
    # unless the block is written wholly in Pahlavi transliteration
    # (capital heterograms, ʾ-bearing words: lʾspyk), which upstream also
    # tags paz on a few nērangs: that block is Pahlavi. Runtime-edited real
    # bytes (no fixture manuscript carries a paz block).
    def test_pazand_keeps_paz_and_a_block_in_pahlavi_transliteration_is_pal
      xml = manuscript("yasna/0005")
            .sub('xml:id="Y0.6a"', 'xml:id="Y0.6a" xml:lang="paz"')
            .sub(/(xml:id="Y0\.5Nerang\.a"[^>]*)xml:lang="pal"/, '\1xml:lang="paz"')
      _number, blocks = Nabu::Adapters::CabManuscriptParser.new.parse(xml, label: "edited")
      pazand = blocks.find { |b| b.id == "Y0.6a" }
      assert_equal "paz", pazand.upstream_language, "the edit must hit"
      assert_equal "paz", pazand.language
      pahlavi = blocks.find { |b| b.id == "Y0.5Nerang.a" }
      assert_equal "paz", pahlavi.upstream_language, "the edit must hit"
      assert_equal "2 ḆYN lʾs-1 bgwptn'", pahlavi.text
      assert_equal "pal", pahlavi.language
      lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                               overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"))
      assert_equal "pal/pazand", lects.resolve("paz", source: "cab-manuscripts")
    end

    def test_new_persian_rides_fas_with_its_code_kept
      persian = block("yasna.0005", "Y0Intro.b")
      assert_equal "fas", persian.language
      assert_equal "pes", persian.annotations["upstream_language"]
    end

    # -- fetch: the listings + the manuscripts lane --------------------------

    def listing(type) = File.read(File.join(FIXTURES, "api", "get_manuscripts-#{type}.xml"))

    def test_fetch_lists_every_ceremony_then_crawls_the_manuscripts
      (C::CEREMONIES.keys - %w[yasna vishtasp]).each do |type|
        stub_request(:get, format(LISTING, type)).to_return(status: 200, body: "<div/>")
      end
      stub_request(:get, format(LISTING, "yasna")).to_return(status: 200, body: listing("yasna"))
      stub_request(:get, format(LISTING, "vishtasp")).to_return(status: 200, body: listing("vishtasp"))
      held = { "yasna/0005" => manuscript("yasna/0005"), "vishtasp/5010" => manuscript("vishtasp/5010") }
      stub_request(:get, MANUSCRIPT).to_return do |request|
        body = held[id_of(request)]
        body ? { status: 200, body: body } : { status: 404, body: "no such manuscript" }
      end
      Dir.mktmpdir do |dir|
        report = quiet_adapter.fetch(dir)
        ids = JSON.parse(File.read(File.join(dir, "map", "listing.json")))["ids"]
        assert_equal 34, ids.size, "21 Yasna + 13 Vištāsp Yašt manuscripts in the two real listings"
        assert_equal "yasna/0005", ids.first
        assert File.file?(File.join(dir, "manuscripts", "yasna", "0005.xml"))
        assert_equal 32, JSON.parse(File.read(File.join(dir, C::LEDGER_FILE)))["denied"].size
        refute_nil report.sha
        assert_equal 2, quiet_adapter.discover(dir).count
        assert_empty quiet_adapter.discovery_skips(dir).notes
      end
    end

    # A crawl of a never-synced tree fetches its own list (the ceremony
    # listings, no manuscript), so a crawl start never needs a sync first.
    def test_the_crawl_list_hook_fetches_the_listings_once
      (C::CEREMONIES.keys - %w[yasna vishtasp]).each do |type|
        stub_request(:get, format(LISTING, type)).to_return(status: 200, body: "<div/>")
      end
      stub_request(:get, format(LISTING, "yasna")).to_return(status: 200, body: listing("yasna"))
      stub_request(:get, format(LISTING, "vishtasp")).to_return(status: 200, body: listing("vishtasp"))
      Dir.mktmpdir do |dir|
        crawler = quiet_adapter
        assert Nabu::PacedCrawl.seeds_census?(crawler)
        assert crawler.paced_crawls(dir).values.all?(&:universe_empty?)
        assert_equal "listing: 34 id(s)", crawler.ensure_crawl_census!(dir)
        refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
        assert_nil crawler.ensure_crawl_census!(dir), "a held list is not fetched again"
        assert_requested :get, format(LISTING, "yasna"), times: 1
        refute Dir.exist?(File.join(dir, "manuscripts")), "the hook fetches no manuscript"
      end
    end

    def test_every_listing_empty_is_refused
      C::CEREMONIES.each_key { |type| stub_request(:get, format(LISTING, type)).to_return(status: 200, body: "<div/>") }
      Dir.mktmpdir do |dir|
        assert_raises(Nabu::FetchError) { quiet_adapter.fetch(dir) }
      end
    end

    def test_the_lane_keeps_its_declared_etiquette
      lane = C::MANUSCRIPT_CRAWL
      assert_equal ["manuscripts", ".cab-manuscripts-crawl.json", 2.0, 100],
                   [lane.name, lane.ledger_file, lane.delay, lane.slice]
      assert_equal %w[yasna rapithwin visperad videvdad vishtasp], C::CEREMONIES.keys
      Dir.mktmpdir { |dir| assert_equal ["manuscripts"], quiet_adapter.paced_crawls(dir).keys }
    end

    # -- the paced-crawl conformance hooks -----------------------------------

    def paced_crawl_engine(dir:, ids:, slice:, script:)
      stub_request(:get, MANUSCRIPT).to_return do |request|
        case script.call(id_of(request))
        when :ok then { status: 200, body: manuscript("yasna/0005") }
        when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
        when :empty then { status: 200, body: '<div id="manuscript_box_translit"><div id="manuscript_viewer"/></div>' }
        when :timeout then raise Net::ReadTimeout
        when :unserved then { status: 500, body: "server error" }
        when :fatal then raise OpenSSL::SSL::SSLError, PacedCrawlDroppedWireLaw::PCD_CERT
        end
      end
      FileUtils.mkdir_p(File.join(dir, "map"))
      File.write(File.join(dir, "map", "listing.json"), JSON.generate({ "ids" => ids }))
      quiet_adapter(slice: slice).manuscript_crawl(dir)
    end

    def paced_crawl_hold!(dir, id)
      FileUtils.mkdir_p(File.join(dir, "manuscripts"))
      File.write(File.join(dir, "manuscripts", "#{id}.xml"), manuscript("yasna/0005"))
    end
  end
end
