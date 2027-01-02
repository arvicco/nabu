# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"

module Adapters
  # it-wikisource: the Italian Wikisource's texts of the 12th–15th
  # centuries. Fixture envelopes are real api.php captures (2027-01-01):
  # the four hand-censused works (a Decameron novella transcluded from
  # Massera's scans, a Milione chapter, the first poem of the Canzoniere
  # with its verse numbers, a Lentini sonnet of doubtful attribution);
  # from the century categories a Guinizelli canzone, the Ritmo
  # cassinese, the Udine hospital's Friulian accounts of 1363, Sacchetti's
  # Stabat Mater of 1388; a contents page with two of its subpages
  # (Cavalcanti's Rime: Rivalta's preface, Guido Orlandi's sonnet), the
  # Vita nuova's contents page and first chapter with Barbi's commentary,
  # Alberti's Rime from a 1966 scan edition with its first poem; and one
  # specimen per rejected grain (a work's root, a Decameron day page,
  # Massera's note, a modern translation, a Commedia canto, a text dated
  # 1500).
  class ItWikisourceTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("it-wikisource")
    ADAPTER = Nabu::Adapters::ItWikisource
    API = ADAPTER::API_URL

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "it-wikisource"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn.end_with?(":#{pageid}") } || flunk("#{pageid} missing")

    def envelope(pageid) = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json")))

    def classed(pageid)
      adapter = conformance_adapter
      adapter.discover(FIXTURES).to_a
      adapter.page_class(envelope(pageid))
    end

    ADMITTED = [1721, 1896, 2278, 6741, 11_397, 11_644, 35_425, 60_611, 469_910, 662_271, 797_266].freeze

    def test_discovery_census_counts_every_rejected_grain
      ids = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last.to_i }
      assert_equal ADMITTED, ids.sort
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 10, skips.skipped_by_rule
      assert_equal(["non-corpus file: manifest.yml"], skips.notes.grep(/non-corpus/),
                   "the fixture sentinel's file only")
      envelopes = Dir.glob("pages/*.json", base: FIXTURES).size
      assert_equal envelopes, ids.size + skips.skipped_by_rule, "every envelope is a document or a counted skip"
      {
        1713 => :excluded, 1715 => :excluded, 525_667 => :apparatus, 345_733 => :apparatus,
        10_389 => :contents, 11_642 => :contents, 469_900 => :contents, 68_103 => :translation,
        1352 => :held, 122_359 => :late
      }.each { |pageid, klass| assert_equal klass, classed(pageid), "#{pageid}: #{envelope(pageid)['title']}" }
      ["2 censused exclusion", "2 editorial apparatus", "3 contents page", "1 translation page",
       "1 page(s) of a work held", "1 page(s) the header dates 1500"].each do |head|
        assert(skips.notes.any? { |note| note.start_with?(head) }, head)
      end
    end

    def test_the_cone_is_the_century_categories_and_the_four_censused_works
      assert_equal ["Categoria:Testi del XII secolo", "Categoria:Testi del XIII secolo",
                    "Categoria:Testi del XIV secolo", "Categoria:Testi del XV secolo"],
                   ADAPTER::CONE[:categories].keys
      assert(ADAPTER::CONE[:categories].values.all?(&:zero?), "direct pages — the year subcategories stay out")
      assert_equal ["Decameron", "Milione", "Canzoniere (Rerum vulgarium fragmenta)", "Poesie (Giacomo da Lentini)"],
                   ADAPTER::CONE[:prefixes]
      days = ADAPTER::EXCLUDED_TITLES.keys.grep(%r{\ADecameron/Giornata })
      assert_equal 10, days.size
    end

    def test_a_decameron_novella_reads_through_the_scan_rendering
      novella = doc(1721)
      assert_equal "ita", novella.language
      assert_equal "Melchisedech giudeo con una novella di tre anella cessa un gran pericolo dal Saladino " \
                   "apparecchiatogli.", novella.passages.first.text
      refute(novella.passages.any? { |passage| passage.text == "[III]" }, "the edition's numeral is numbering")
      assert_equal "Giovanni Boccaccio", novella.metadata["author"]
      assert_match(/Massera.*Laterza, 1927/, novella.metadata["edition"])
      assert_equal "100%", novella.metadata["proofread"]
      assert_equal "scan-backed", novella.metadata["scan"]
      assert_equal "index: Boccaccio - Decameron I.djvu", novella.metadata["base_edition"]
    end

    def test_the_decameron_day_introductions_stay_text
      adapter = conformance_adapter
      assert_nil adapter.wikitext_class("Decameron/Giornata prima/Introduzione", "{{IncludiIntestazione}}")
      assert_equal :apparatus, adapter.wikitext_class("Facezie (Poggio Bracciolini)/Introduzione",
                                                      "{{IncludiIntestazione}}")
    end

    def test_verse_numbers_never_glue_onto_the_verse
      sonnet = doc(2278)
      assert_equal "Voi ch’ascoltate in rime sparse il suono", sonnet.passages.first.text.lines.first.chomp
      assert_includes sonnet.passages[1].text, "del vario stile in ch’io piango et ragiono\n"
      refute(sonnet.passages.any? { |passage| passage.text.match?(/\p{L}\d|^\d/) })
      assert_equal "Francesco Petrarca", sonnet.metadata["author"]
      assert_equal "75%", sonnet.metadata["proofread"]
      assert_equal "no scan", sonnet.metadata["scan"]
      assert_match(/not named/, sonnet.metadata["edition"])
    end

    def test_a_doubtful_attribution_rides_as_the_wiki_states_it
      poem = doc(60_611)
      assert_equal "Giacomo da Lentini", poem.metadata["author"]
      assert_match(/\Adoubtful/, poem.metadata["attribution"])
      assert poem.passages.first.text.start_with?("Guardando basalisco velenoso\n")
      assert_nil doc(11_397).metadata["attribution"]
    end

    def test_the_censused_works_keep_their_researched_dates
      date = doc(11_397).metadata["date"]
      assert_equal [1298, 1320, "composition"], date.values_at("not_before", "not_after", "class")
      assert_equal "census", doc(11_397).metadata["date_basis"]
      assert_match(/Genoa/, doc(11_397).metadata["place"])
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["it-wikisource"]
      ADAPTER::WORKS.each do |work|
        assert_operator work.date["not_before"], :>=, 960, work.root
        assert_operator work.date["not_after"], :<=, 1400, work.root
        assert ADAPTER.new.pre_modern?("#{work.root}/x", ""), "#{work.root}: held whatever its edition"
      end
    end

    def test_a_category_page_is_dated_by_its_header
      canzone = doc(6741)
      assert_equal "Guido Guinizelli", canzone.metadata["author"]
      assert_equal [1201, 1300, "composition"], canzone.metadata["date"].values_at("not_before", "not_after", "class")
      assert_equal "Anno di pubblicazione: XIII secolo (the wiki's header)", canzone.metadata["date"]["raw"]
      assert_equal "header", canzone.metadata["date_basis"]
      assert_equal "canzoni", canzone.metadata["genre"]
      assert canzone.passages.first.text.start_with?("Al cor gentil rempaira sempre amore\n")
      ritmo = doc(35_425)
      assert_equal [1101, 1200], ritmo.metadata["date"].values_at("not_before", "not_after")
      assert ritmo.passages.first.text.start_with?("Eo, siniuri, s'eo fabello,")
    end

    def test_the_proofreading_notice_is_never_a_passage
      documents.each do |document|
        refute(document.passages.any? { |passage| passage.text.start_with?("Questo testo è") }, document.title)
      end
    end

    def test_the_friulian_accounts_of_udine_read_as_friulian
      accounts = doc(797_266)
      assert_equal "fur", accounts.language
      assert(accounts.passages.all? { |passage| passage.language == "fur" })
      assert accounts.passages.first.text.start_with?("Millesimo CCC. lxiij. adi di março v.\nIn la vila de Cerpa.")
      assert_equal [1301, 1400], accounts.metadata["date"].values_at("not_before", "not_after")
    end

    def test_a_subpage_reads_under_its_contents_pages_header_and_signs_its_own_author
      sonnet = doc(662_271)
      assert_equal ["contents:Rime (Cavalcanti)"], sonnet.metadata["cone"]
      assert_equal "Guido Orlandi", sonnet.metadata["author"], "the correspondent signs his own poem"
      assert_equal "Rime (Cavalcanti)", sonnet.metadata["work"]
      assert_equal [1201, 1300], sonnet.metadata["date"].values_at("not_before", "not_after")
      assert_equal "curatore: Ercole Rivalta · scan: Indice:Rime (Cavalcanti).djvu", sonnet.metadata["edition"]
      assert_equal %w[100% scan-backed], sonnet.metadata.values_at("proofread", "scan")
      assert(sonnet.passages.any? { |passage| passage.text.start_with?("A suon di trombe anzi che di corno,") })
    end

    def test_a_volgarizzamento_before_1500_is_text_dated_by_its_translation
      stabat = doc(1896)
      assert_equal "ita", stabat.language
      assert_equal "Franco Sacchetti", stabat.metadata["translator"]
      assert_equal [1388, 1388], stabat.metadata["date"].values_at("not_before", "not_after")
      assert_equal "translation", stabat.metadata["date_basis"]
    end

    def test_a_fifteenth_century_text_in_a_modern_scan_edition_is_held
      poem = doc(11_644)
      assert_match(/1966/, poem.metadata["base_edition"], "the edition statement names its year")
      assert_equal [1401, 1500], poem.metadata["date"].values_at("not_before", "not_after")
      assert poem.passages.last.text.start_with?("Io vidi già seder nell’arme irato\n")
    end

    def test_the_editors_commentary_beside_a_chapter_is_cut_off
      chapter = doc(469_910)
      assert chapter.passages.first.text.start_with?("In quella parte del libro de la mia memoria")
      refute(chapter.passages.any? { |passage| passage.text.include?("Todeschini") }, "Barbi's commentary")
      assert_equal "Dante Alighieri", chapter.metadata["author"]
      assert_equal %w[25% scan-backed], chapter.metadata.values_at("proofread", "scan")
    end

    def test_fetch_walks_the_contents_pages_subpages_with_the_wiki_s_maxlag
      subpages = [envelope(345_733), envelope(662_271)]
      root = envelope(10_389)
      pages = [root, *subpages].to_h { |page| [page["title"], page] }
      stub_request(:get, /#{Regexp.escape(API)}.*list=categorymembers/).to_return do |request|
        title = params(request).fetch("cmtitle")
        members = title == "Categoria:Testi del XIII secolo" ? [{ "ns" => 0, "title" => root["title"] }] : []
        { body: JSON.generate("query" => { "categorymembers" => members }) }
      end
      stub_request(:get, /#{Regexp.escape(API)}.*list=allpages/).to_return do |request|
        titles = params(request).fetch("apprefix") == "Rime (Cavalcanti)/" ? subpages.map { |page| page["title"] } : []
        { body: JSON.generate("query" => { "allpages" => titles.map { |title| { "title" => title } } }) }
      end
      stub_request(:get, /#{Regexp.escape(API)}.*prop=revisions/).to_return do |request|
        found = params(request).fetch("titles").split("|").filter_map { |title| pages[title] }
        { body: JSON.generate("query" => { "pages" => found.to_h do |page|
          [page["pageid"].to_s, { "pageid" => page["pageid"], "ns" => 0, "title" => page["title"],
                                  "revisions" => [{ "revid" => page["revid"], "timestamp" => page["timestamp"],
                                                    "slots" => { "main" => { "*" => page["wikitext"] } } }] }]
        end }) }
      end
      stub_request(:get, /#{Regexp.escape(API)}.*action=parse/).to_return do |request|
        assert_equal subpages.last["revid"].to_s, params(request).fetch("oldid"), "only the admitted page renders"
        { body: JSON.generate("parse" => { "text" => { "*" => subpages.last["html"] } }) }
      end
      Dir.mktmpdir do |workdir|
        ADAPTER.new(delay: 0).fetch(workdir)
        written = Dir.glob("pages/*.json", base: workdir).map { |path| File.basename(path, ".json").to_i }.sort
        assert_equal [10_389, 345_733, 662_271], written
        sonnet = JSON.parse(File.read(File.join(workdir, "pages", "662271.json")))
        assert_equal ["contents:Rime (Cavalcanti)"], sonnet["cone"]
        assert_equal subpages.last["html"], sonnet["html"]
        assert_nil JSON.parse(File.read(File.join(workdir, "pages", "345733.json")))["html"], "apparatus: no render"
      end
      assert_requested(:get, /maxlag=5/, at_least_times: 1)
      assert_not_requested(:get, /#{Regexp.escape(API)}(?!.*maxlag=5)/)
    end

    def test_a_lagged_answer_waits_and_asks_again
      stub_request(:get, /#{Regexp.escape(API)}.*meta=siteinfo/).to_return(
        { body: JSON.generate("error" => { "code" => "maxlag", "info" => "Waiting for a database server" }) },
        { body: JSON.generate("query" => { "general" => {} }) }
      )
      payload = ADAPTER.new(delay: 0).send(:get_json, "action" => "query", "meta" => "siteinfo", "format" => "json")
      assert_equal({ "general" => {} }, payload["query"])
    end

    def test_the_fetch_declares_its_read
      declaration = ADAPTER.fetch_declaration
      assert_operator declaration[:requests], :>, 6_000
      assert_equal Nabu::WikiFetch::DELAY, declaration[:delay]
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "it-wikisource", name: "it", license_class: "attribution",
                                          adapter_class: "Nabu::Adapters::ItWikisource")
      first = Nabu::Store::Loader.new(db: catalog, source: source)
                                 .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal ADMITTED.size, first.added
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end

    private

    def params(request) = URI.decode_www_form(URI(request.uri.to_s).query).to_h
  end
end
