# frozen_string_literal: true

require "json"
require "test_helper"
require "support/adapter_conformance"
require "support/store_test_db"

module Adapters
  # my-wikisource: Burmese literature by period on the Burmese Wikisource.
  # Fixture envelopes are real api.php captures (2026-12-25) — see the
  # README.
  class MyWikisourceTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("my-wikisource")
    API = "https://my.wikisource.org/w/api.php"

    def conformance_adapter = Nabu::Adapters::MyWikisource.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "my-wikisource"

    def adapter = @adapter ||= Nabu::Adapters::MyWikisource.new(delay: 0)

    def documents
      @documents ||= adapter.discover(FIXTURES).map { |ref| adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn == "urn:nabu:my-wikisource:#{pageid}" } || flunk("#{pageid} missing")

    def test_five_works_of_five_periods_admitted
      assert_equal([863, 1056, 1078, 3170, 4185].map { |id| "urn:nabu:my-wikisource:#{id}" },
                   documents.map(&:urn).sort_by { |urn| urn[/\d+\z/].to_i })
      periods = documents.to_h { |d| [d.urn[/\d+\z/].to_i, d.metadata["period"]] }
      assert_equal "Pagan (ပုဂံခေတ်)", periods[4185]
      assert_equal "Pinya (ပင်းယခေတ်)", periods[1078]
      assert_equal "Ava (အင်းဝခေတ်)", periods[3170]
      assert_equal "Taungoo (တောင်ငူခေတ်)", periods[1056]
      assert_equal "Konbaung (ကုန်းဘောင်ခေတ်)", periods[863]
    end

    def test_pagan_stone_inscription_skips_as_held_in_obi
      refute_includes adapter.discover(FIXTURES).map(&:id), "urn:nabu:my-wikisource:858"
      skips = adapter.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule
      assert_match(/1 page\(s\) skipped by rule: stone inscription held in obi-burmese/, skips.notes.join)
    end

    def test_lect_by_period
      assert_equal "obr", doc(4185).language, "Pagan: Old Burmese"
      assert_equal "obr", doc(1078).language, "Pinya: Old Burmese"
      assert_equal "obr", doc(3170).language, "Ava: Old Burmese, to the 16th century"
      assert_equal "my", doc(1056).language, "Taungoo, dated only by the period that straddles 1555: Burmese"
      assert_equal "my", doc(863).language
      assert(doc(4185).passages.all? { |p| p.language == "obr" })
    end

    # Old Burmese runs to the fall of Ava (1555): a Taungoo work whose own
    # year falls before it is Old Burmese, one after it Burmese (staged by
    # the date band onto Middle Burmese).
    def test_a_taungoo_year_before_1555_is_old_burmese
      envelope = JSON.parse(File.read(File.join(FIXTURES, "pages", "1056.json")))
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "pages"))
        { "1530" => "obr", "1580" => "my" }.each do |year, lect|
          page = envelope.merge("wikitext" => envelope["wikitext"].sub(/\| year\s*= *\n/, "| year = #{year}\n"))
          File.write(File.join(dir, "pages", "1056.json"), JSON.generate(page))
          fresh = Nabu::Adapters::MyWikisource.new(delay: 0) # the parse memo is per page id
          parsed = fresh.parse(fresh.discover(dir).first)
          assert_equal [year.to_i, year.to_i], parsed.metadata["date"].values_at("not_before", "not_after")
          assert_equal lect, parsed.language, "Taungoo year #{year}"
        end
      end
    end

    def test_period_band_dates_an_undated_work
      assert_equal({ "not_before" => 1044, "not_after" => 1297, "class" => "composition",
                     "raw" => "Pagan period (ပုဂံခေတ်), 1044–1297" }, doc(4185).metadata["date"])
      assert_equal "Ava period (အင်းဝခေတ်), 1364–1555", doc(3170).metadata.dig("date", "raw")
    end

    def test_a_bare_year_inside_the_period_is_ce
      date = doc(863).metadata["date"]
      assert_equal [1781, 1781], [date["not_before"], date["not_after"]]
      assert_equal "1781", doc(863).metadata["year_stated"]
    end

    def test_an_approximate_year_is_not_read
      assert_equal "သက္ကရာဇ် ၇၀၀ ကျော်ခန့်", doc(1078).metadata["year_stated"]
      assert_equal [1297, 1364], doc(1078).metadata["date"].values_at("not_before", "not_after")
    end

    def test_stated_year_rule
      pagan = Nabu::Adapters::MyWikisource::PERIODS.first
      assert_equal [1275, 1276], adapter.stated_year("သက္ကရာဇ် ၆၃၇", pagan), "the Burmese era, +638/639"
      assert_equal [1113, 1113], adapter.stated_year("1113", pagan), "a bare year inside the period is CE"
      assert_equal [1284, 1285], adapter.stated_year("646", pagan), "outside as CE, inside as the Burmese era"
      assert_nil adapter.stated_year("1120", Nabu::Adapters::MyWikisource::PERIODS[2]), "neither reading fits Ava"
      assert_nil adapter.stated_year("သက္ကရာဇ် ၇၀၀ ခန့်", pagan)
      assert_nil adapter.stated_year(nil, pagan)
    end

    def test_author_genre_and_textquality
      assert_equal "အနန္တသူရိယအမတ်", doc(4185).metadata["author"]
      assert_equal "လင်္ကာ", doc(4185).metadata["genre"]
      assert_equal "75%", doc(4185).metadata["textquality"], "the page's {{TextQuality|75%}}"
      assert_equal "unmarked", doc(863).metadata["textquality"]
      assert_equal "လူးတား", doc(863).metadata["genre"]
      assert_equal "ဧချင်း", doc(1056).metadata["genre"]
      assert_equal "ပျို့", doc(3170).metadata["genre"]
      assert_equal "ပယ်သူငယ်စား ရှင်မြတ်ခေါင်", doc(1056).metadata["author"]
    end

    def test_witness_notes_are_the_base_edition_not_text
      d = doc(863)
      assert_match(/ဟံသာဝတီပုံနှိပ်တိုက်/, d.metadata["base_edition"], "the 1907 Hanthawaddy print is named")
      refute(d.passages.any? { |p| p.text.include?("ဟံသာဝတီပုံနှိပ်တိုက်") }, "the witness list is not text")
      refute(d.passages.any? { |p| p.text.include?("(မ) (ဟ)") }, "the variant footnotes leave the text")
      assert_equal "unstated", doc(1056).metadata["base_edition"]
    end

    def test_verse_text_rides_verbatim
      poem = doc(4185)
      assert_equal "mixed", poem.metadata["grain"], "the <poem> lines, then the anthology reading as a list"
      assert(poem.passages.any? { |p| p.text == "သူတည်းတစ်ယောက်၊ ကောင်းဖို့ရောက်မူ" })
      assert_equal "verse", doc(1056).metadata["grain"]
      assert(doc(1056).passages.first.text.start_with?("(၁) တစ်စင်းနေတည်၊ စစ်ကိုင်းသည်ကား၊"))
    end

    def test_each_heading_keeps_its_own_quotation
      ratu = doc(1078)
      assert_equal(%w[၂၊၃၊၃၊၁။ ၂၊၃၊၃၊၂။ ၂၊၃၊၃၊၃။ ၂၊၃၊၃၊၄။], ratu.passages.map { |p| p.annotations["section"] })
      assert_equal "“မရဏာသန်၊ ဇောငါးတန်လျှင်။”", ratu.passages[1].text
    end

    def test_see_also_list_is_not_text
      pyo = doc(3170)
      refute(pyo.passages.any? { |p| p.text.include?("(ရခိုင်)") }, "the see-also link is furniture")
      assert_equal([1, 2, 3], pyo.passages.map { |p| p.annotations["stanza"] })
    end

    def test_cone_is_the_six_period_categories
      assert_equal %w[ပုဂံခေတ် ပင်းယခေတ် အင်းဝခေတ် တောင်ငူခေတ် ညောင်ရမ်းခေတ် ကုန်းဘောင်ခေတ်],
                   adapter.cone.map(&:label)
      assert_equal "Category:ပုဂံခေတ်", adapter.cone.first.category
      assert_equal 3.0, Nabu::Adapters::MyWikisource::DELAY
    end

    def test_fetch_walks_the_periods_and_writes_envelopes
      Dir.mktmpdir do |dir|
        stub_request(:get, /#{Regexp.escape(API)}.*list=categorymembers/).to_return do |request|
          title = URI.decode_www_form(URI(request.uri.to_s).query).to_h["cmtitle"]
          members = if title == "Category:ပုဂံခေတ်"
                      [{ "ns" => 0, "title" => "မြကန်" },
                       { "ns" => 102, "title" => "စာရေးသူ:X" }]
                    else
                      []
                    end
          { body: JSON.generate("query" => { "categorymembers" => members }) }
        end
        stub_request(:get, /#{Regexp.escape(API)}.*prop=revisions/).to_return(
          body: JSON.generate("query" => { "pages" => { "2863" => {
                                "pageid" => 2863, "ns" => 0, "title" => "မြကန်",
                                "revisions" => [{ "revid" => 9, "timestamp" => "2024-10-10T00:00:00Z",
                                                  "slots" => { "main" => { "*" => "<poem>က</poem>" } } }],
                                "categories" => [{ "title" => "ကဏ္ဍ:ပုဂံခေတ်" }]
                              } } })
        )
        report = adapter.fetch(dir)
        envelope = JSON.parse(File.read(File.join(dir, "pages", "2863.json")))
        assert_equal ["ပုဂံခေတ်"], envelope["cone"]
        assert_equal ["ကဏ္ဍ:ပုဂံခေတ်"], envelope["categories"]
        assert_match(/1 of 1 cone titles/, report.notes)
      end
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "my-wikisource", name: "my", license_class: "attribution",
                                          adapter_class: "Nabu::Adapters::MyWikisource")
      first = Nabu::Store::Loader.new(db: catalog, source: source)
                                 .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal 5, first.added
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
