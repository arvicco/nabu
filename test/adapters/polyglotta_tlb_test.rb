# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "support/paced_crawl_conformance"
require "tmpdir"

module Adapters
  # The Thesaurus Literaturae Buddhicae of the Bibliotheca Polyglotta
  # (polyglotta.uio.no, ed. Jens Braarvig; "Any fair use of the texts is
  # allowed under general Open Access conditions" → class attribution):
  # Buddhist texts aligned sentence by sentence in Sanskrit, Tibetan,
  # Chinese and other languages, one full-text page per text, crawled on
  # the paced-crawl rail. Each ancient-language version is its own
  # document (urn:nabu:polyglotta-tlb:v<vid>-<lang><n>), its passages keyed
  # by the sentence number the versions share, so siblings align by
  # suffix. Fixtures (README): the library page whole and six trimmed
  # full-text pages — the Heart Sūtra (sixteen versions), the
  # Akṣayamatinirdeśa (a reconstruction and a ṭīkā), TYKYN (Uyghur), a
  # headerless Vinaya page, a page with a Comments column, and the
  # rejected Grammar of Buddhist Chinese.
  class PolyglottaTlbTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("polyglotta-tlb")
    T = Nabu::Adapters::PolyglottaTlb
    PREFIX = "urn:nabu:polyglotta-tlb:"
    TEXT = %r{\Ahttps://polyglotta\.uio\.no(?::443)?/index\.php\?(?=.*page=fulltext)}

    def conformance_adapter = T.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "polyglotta-tlb"

    def quiet_adapter(slice: T::SLICE) = T.new(delay: 0, slice: slice, timeout_backoff: 0)

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(tail) = documents.find { |d| d.urn == "#{PREFIX}#{tail}" } || flunk("#{tail} missing")

    def passage(tail, num)
      doc(tail).passages.find { |p| p.urn == "#{PREFIX}#{tail}:#{num}" } || flunk("#{tail}:#{num}")
    end

    def raw(*parts) = File.binread(File.join(FIXTURES, *parts))

    # The requested text's vid (WebMock hands the query normalized).
    def vid_of(request) = request.uri.query.to_s[/(?:\A|&)vid=(\d+)/, 1]

    # --- manifest + census ----------------------------------------------------

    def test_manifest_quotes_the_terms_and_is_attribution
      manifest = T.manifest
      assert_equal "polyglotta-tlb", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "Any fair use of the texts is allowed under general Open Access conditions."
      assert_includes manifest.license, "Jens Braarvig and the Norwegian Institute of Philology"
      assert_equal "polyglotta-fulltext-html", manifest.parser_family
    end

    def test_the_library_page_lists_96_texts_in_page_order
      census = T.library_census(raw("map", "library.html"))
      assert_equal 96, census.size
      assert_equal %w[1183 Akṣayamatinirdeśa], census.first.values_at(:vid, :title)
      assert_equal ["1128", "Viśeṣamitra: Vinayasaṃgraha"], census.last.values_at(:vid, :title)
      assert_equal(census.map { |e| e[:vid] }.uniq, census.map { |e| e[:vid] })
    end

    # --- discover + skips -----------------------------------------------------

    def test_each_ancient_version_is_its_own_document_in_library_order
      expected = %w[v1183-xct1 v1183-xct2 v1183-lzh1 v1183-lzh2 v427-san1 v427-xct1 v339-xct1
                    v1175-san1 v1175-san2 v1175-san3 v1175-san4 v1175-lzh1 v1175-lzh2 v1175-lzh3 v1175-lzh4
                    v1175-lzh5 v1175-lzh6 v1175-lzh7 v1175-xct1 v1175-xct2 v843-oui1 v843-oui2 v843-lzh1]
      assert_equal expected.map { |tail| "#{PREFIX}#{tail}" }, conformance_adapter.discover(FIXTURES).map(&:id)
    end

    def test_modern_reconstructed_and_editorial_columns_and_the_grammar_skip_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 0, skips.unrecognized
      notes = skips.notes
      assert(notes.any? { |n| n.start_with?("v975: ") && n.include?("modern reference grammar") })
      assert(notes.any? { |n| n.start_with?("v1183 column 2 ") && n.include?("modern reconstruction") })
      assert(notes.any? { |n| n.start_with?("v1183 column 3 ") && n.include?("modern rendering (English)") })
      assert(notes.any? { |n| n.start_with?("v427 column 3 ") && n.include?("editorial comments") })
      assert(notes.any? { |n| n.start_with?("v843 column 4 ") && n.include?("modern rendering (French)") })
      assert_equal(3, notes.count { |n| n.start_with?("v1175 ") && n.include?("modern rendering (English)") })
      # 1 grammar + 2 (v1183) + 1 (v427) + 1 (v843) + 3 (v1175)
      assert_equal 8, skips.skipped_by_rule
    end

    def test_a_stray_file_is_unrecognized
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(%w[map texts].map { |d| File.join(FIXTURES, d) }, dir)
        File.write(File.join(dir, "texts", "zzz.html"), "<html></html>")
        skips = conformance_adapter.discovery_skips(dir)
        assert_equal 1, skips.unrecognized
        assert_includes skips.notes, "non-corpus file: texts/zzz.html"
      end
    end

    # --- parse ------------------------------------------------------------------

    def test_versions_share_the_sentence_numbers_so_siblings_align
      assert_equal "#{PREFIX}v1175-san3:13", doc("v1175-san3").passages.last.urn
      assert_equal "(849b24)般若波羅蜜多心經", passage("v1175-lzh4", 1).text
      assert_equal "prajñāpāramitāhṛdayasutram | [vistaramātṛkā]", passage("v1175-san3", 1).text
      assert passage("v1175-xct2", 1).text.start_with?("(144b6)|| rgya gar skad du")
      first_numbers = %w[san1 lzh1 xct1].map { |v| doc("v1175-#{v}").passages.first.urn.split(":").last }
      assert_equal %w[1 1 1], first_numbers
    end

    def test_languages_titles_and_version_labels
      assert_equal "san-Latn", doc("v1175-san1").language
      assert_equal "lzh", doc("v1175-lzh2").language
      assert_equal "xct-Latn", doc("v1175-xct1").language
      assert_equal "oui", doc("v843-oui1").language
      lzh2 = doc("v1175-lzh2")
      assert_equal "PP: Prajñāpāramitāhṛdaya — Chi: Xuanzang 玄奘 (649CE) T.251 848c4 - 848c23", lzh2.title
      meta = lzh2.metadata
      assert_equal "Chi: Xuanzang 玄奘 (649CE) T.251 848c4 - 848c23", meta.fetch("label")
      assert_equal "1175", meta.fetch("vid")
      assert_equal "6285", meta.fetch("version_id")
      assert_equal "Chinese", meta.fetch("language_class")
      assert_equal "251", meta.fetch("taisho")
      assert_equal "Prajñāpāramitā", meta.fetch("collection")
      assert_equal "Prajñāpāramitāhṛdaya", meta.fetch("work")
    end

    def test_a_translators_date_on_the_label_dates_the_version
      assert_equal({ "not_before" => 649, "not_after" => 649, "class" => "composition", "raw" => "649CE" },
                   doc("v1175-lzh2").metadata.fetch("date"))
      assert_equal({ "not_before" => 402, "not_after" => 412, "class" => "composition", "raw" => "402-412CE" },
                   doc("v1175-lzh1").metadata.fetch("date"))
      assert_equal({ "not_before" => 701, "not_after" => 900, "class" => "composition", "raw" => "8-9th century" },
                   doc("v1175-xct1").metadata.fetch("date"))
      assert_equal 200, doc("v843-lzh1").metadata.fetch("date").fetch("not_before")
      refute doc("v1175-san1").metadata.key?("date"), "an edition year (Vaidya 1961) is not a date of the text"
    end

    def test_the_title_prefix_names_an_author_or_a_collection
      assert_nil doc("v1183-xct1").metadata["author"]
      assert_equal "Mūlasarvāstivādavinaya", doc("v427-san1").metadata.fetch("collection")
      assert_equal({ "author" => "Nāgārjuna", "work" => "Mūlamadhyamakakārikā" },
                   T.title_facets("Nāgārjuna: Mūlamadhyamakakārikā"))
      assert_equal({ "collection" => "Mūlasarvāstivādavinaya", "section" => "MSV 1,11",
                     "work" => "Pāṇḍulohitakavastu" }, T.title_facets("MSV 1,11: Pāṇḍulohitakavastu"))
      assert_equal({ "collection" => "Schøyen Collection", "work" => "Brāhmī" },
                   T.title_facets("Schøyen Collection: Brāhmī"))
      assert_equal({ "work" => "TYKYN" }, T.title_facets("TYKYN"))
    end

    def test_footnote_markers_leave_the_text_and_their_notes_ride_the_passage
      dana = passage("v1175-lzh7", 12)
      assert dana.text.start_with?("(9)怛[寧*也](切身) 他(引)(一句) 唵(引)"), dana.text
      refute_match(/\)1 /, dana.text)
      assert_equal ["切身＝就身切＜元＞, 寧也切＜明＞", "句〕－＜明＞", "引〕－＜三＞＜宮＞"],
                   dana.annotations.fetch("notes")
      assert_equal "8959546", dana.annotations.fetch("cell")
    end

    def test_letterless_cells_mint_no_passage
      san4 = doc("v1175-san4")
      assert_equal 6, san4.passages.size
      assert_equal "3", san4.passages.first.urn.split(":").last
    end

    def test_a_headerless_page_is_one_version_in_reading_order
      vinaya = doc("v339-xct1")
      assert_equal "xct-Latn", vinaya.language
      assert_equal "MSV 3,01: Bhikṣuṇīvibhaṅga", vinaya.title
      assert_equal(%w[1 2 3], vinaya.passages.map { |p| p.urn.split(":").last })
      assert vinaya.passages.first.text.start_with?("[Bhikṣuṇīvibhaṅga](25b1) rgya gar skad du")
    end

    def test_uyghur_transliteration_and_normalised_text_are_two_versions
      assert_equal "PW (8) N’ ’MK’K LYK YYR ’RMYŠ N’KLWK (V,1) TWXDWM MN", passage("v843-oui1", 24).text
      assert_equal "bu (8) nä ämgäk-lig yer ermiš näglük (V,1) toɣdum men", passage("v843-oui2", 24).text
    end

    def test_passage_counts
      counts = documents.to_h { |d| [d.urn.delete_prefix(PREFIX), d.passages.size] }
      assert_equal 23, counts.size
      assert_equal([19, 20, 17, 15], %w[v1183-xct1 v1183-xct2 v1183-lzh1 v1183-lzh2].map { |k| counts.fetch(k) })
      assert_equal(24 + 24 + 10, %w[v843-oui1 v843-oui2 v843-lzh1].sum { |k| counts.fetch(k) })
    end

    def test_load_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "polyglotta-tlb", name: "TLB", adapter_class: T.name,
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 23, first.added
      assert_equal 0, first.errored
      passages = db[:passages].count
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 23, second.skipped
      assert_equal passages, db[:passages].count
    ensure
      db&.disconnect
    end

    # --- fetch: the library page, then the paced text lane -----------------------

    def stub_library = stub_request(:get, T::LIBRARY_URL).to_return(status: 200, body: raw("map", "library.html"))

    def test_the_crawl_list_hook_fetches_the_library_page_once
      library = stub_library
      Dir.mktmpdir do |dir|
        crawler = quiet_adapter
        assert Nabu::PacedCrawl.seeds_census?(crawler)
        assert crawler.paced_crawls(dir).values.all?(&:universe_empty?)
        assert_equal "library: 95 text(s)", crawler.ensure_crawl_census!(dir)
        refute crawler.paced_crawls(dir).values.any?(&:universe_empty?)
        assert_nil crawler.ensure_crawl_census!(dir), "a held library page is not fetched again"
        assert_requested library, times: 1
        refute Dir.exist?(File.join(dir, "texts")), "the hook fetches no text"
      end
    end

    def test_fetch_reads_the_library_then_the_full_text_pages_skipping_the_grammar
      stub_library
      stub_request(:get, TEXT).to_return do |request|
        vid = vid_of(request)
        path = File.join(FIXTURES, "texts", "#{vid}.html")
        File.file?(path) ? { status: 200, body: File.binread(path) } : { status: 404, body: "Not Found" }
      end
      Dir.mktmpdir do |dir|
        report = quiet_adapter.fetch(dir)
        assert_equal %w[1175.html 1183.html 339.html 427.html 843.html], Dir.children(File.join(dir, "texts")).sort
        ledger = JSON.parse(File.read(File.join(dir, T::LEDGER_FILE)))
        assert_equal 90, ledger.fetch("denied").size
        assert_not_requested :get, format(T::TEXT_URL, "975")
        refute_nil report.sha
        assert_equal 23, quiet_adapter.discover(dir).count
      end
    end

    def test_a_page_without_text_blocks_is_ledgered_empty_not_stored
      stub_library
      stub_request(:get, TEXT).to_return(status: 200, body: "<html><body>no such volume</body></html>")
      Dir.mktmpdir do |dir|
        quiet_adapter(slice: 1).fetch(dir)
        refute Dir.exist?(File.join(dir, "texts"))
        ledger = JSON.parse(File.read(File.join(dir, T::LEDGER_FILE)))
        assert_equal ["1183"], ledger.fetch("empty")
      end
    end

    def test_the_lane_keeps_its_declared_etiquette
      lane = T::TEXT_CRAWL
      assert_equal ["texts", ".polyglotta-tlb-crawl.json", 5.0, 100],
                   [lane.name, lane.ledger_file, lane.delay, lane.slice]
      assert_equal 1, lane.schedule.slices_per_phase
    end

    # -- the paced-crawl conformance hooks -----------------------------------

    def write_library(dir, ids)
      FileUtils.mkdir_p(File.join(dir, "map"))
      links = ids.map { |id| "<div class='bverknavn'><a href='/index.php?page=volume&amp;vid=#{id}'>T#{id}</a></div>" }
      File.write(File.join(dir, "map", "library.html"), "<html><body>#{links.join}</body></html>")
    end

    def paced_crawl_engine(dir:, ids:, slice:, script:)
      stub_request(:get, TEXT).to_return do |request|
        case script.call(vid_of(request))
        when :ok then { status: 200, body: raw("texts", "843.html") }
        when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
        when :empty then { status: 200, body: "<html><body></body></html>" }
        when :timeout then raise Net::ReadTimeout
        when :fatal then { status: 500, body: "server error" }
        end
      end
      write_library(dir, ids)
      quiet_adapter(slice: slice).text_crawl(dir)
    end

    def paced_crawl_hold!(dir, id)
      FileUtils.mkdir_p(File.join(dir, "texts"))
      File.binwrite(File.join(dir, "texts", "#{id}.html"), raw("texts", "843.html"))
    end
  end
end
