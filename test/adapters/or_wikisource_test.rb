# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"

module Adapters
  # or-wikisource: the pre-modern works on the Odia Wikisource. Fixture
  # envelopes are real api.php captures (2026-12-28): eight admitted pages
  # (Sāraḷā's Ādi Parba with its apparatus, the Bhāgabata, the Harivaṃśa,
  # the Lakṣmī Purāṇa, the Jagamohana Rāmāyaṇa, two songs, a cautiśā keyed
  # below an empty scan transclusion) and one specimen per rejected grain
  # (a contents page, a stub work's contents, an empty transclusion).
  class OrWikisourceTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("or-wikisource")
    API = Nabu::Adapters::OrWikisource::API_URL

    def conformance_adapter = Nabu::Adapters::OrWikisource.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "or-wikisource"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn.end_with?(":#{pageid}") } || flunk("#{pageid} missing")

    def texts(pageid) = doc(pageid).passages.map(&:text)

    def envelope(pageid) = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json")))

    def test_discovery_census_counts_every_rejected_grain
      ids = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last.to_i }
      assert_equal [74, 1868, 2547, 3971, 5585, 7155, 10_693, 11_624], ids.sort
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [3, 0], [skips.skipped_by_rule, skips.unrecognized]
      adapter = conformance_adapter
      assert_equal :contents, adapter.page_class(envelope(1301)), "the Bhāgabata's table of contents"
      assert_equal :contents, adapter.page_class(envelope(11_190)), "the Caupadī Ratnākara: contents, no text"
      assert_equal :empty, adapter.page_class(envelope(8643)), "Kānta Koili: the scan sections do not exist"
      assert(skips.notes.any? { |note| note.start_with?("2 contents page(s)") })
      assert(skips.notes.any? { |note| note.start_with?("1 page(s) whose rendering carries no text") })
    end

    def test_an_uncensused_page_is_unrecognized_never_admitted
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "pages"))
        page = envelope(3971).merge("title" => "ଛମାଣ ଆଠଗୁଣ୍ଠ")
        File.write(File.join(dir, "pages", "3971.json"), JSON.generate(page))
        adapter = conformance_adapter
        assert_empty adapter.discover(dir).to_a
        skips = adapter.discovery_skips(dir)
        assert_equal [0, 1], [skips.skipped_by_rule, skips.unrecognized]
        assert_equal ["uncensused page: ଛମାଣ ଆଠଗୁଣ୍ଠ"], skips.notes
      end
    end

    def test_the_cone_is_the_censused_works
      cone = Nabu::Adapters::OrWikisource::CONE
      assert_includes cone[:prefixes], "ଓଡ଼ିଆ ଭାଗବତ"
      assert_includes cone[:prefixes], "ହରିବଂଶ"
      assert_includes cone[:titles], "ସାରଳା ମହାଭାରତ"
      assert_equal 76, Nabu::Adapters::OrWikisource::WORKS.size
      assert_equal 16, cone[:prefixes].size
      Nabu::Adapters::OrWikisource::WORKS.each do |work|
        assert Nabu::Adapters::OrWikisource::POETS.key?(work.poet), work.root
      end
    end

    # The opening of the Ādi Parba as the page keys it (fixed from the page's
    # own text: it is keyed from an edition the page does not name, not
    # transcluded from a scan).
    def test_saralas_adi_parba_opens_with_the_ganesha_invocation_in_odia
      sarala = doc(7155)
      assert_equal "ory", sarala.language
      assert(sarala.passages.all? { |passage| passage.language == "ory" })
      assert sarala.passages.first.text.end_with?("ଜୟତୁ ଦଧି-ମଙ୍ଗଳ ବିଘ୍ନରାଜ\nଯାହାର ପ୍ରସନ୍ନେ ସିଦ୍ଧ ହୁଅଇ ସର୍ବକାର୍ଯ୍ୟ ।୧ ।")
      assert_includes texts(7155), "ସକଳ ବିଘ୍ନବିନାଶନ ଜୟତୁ ଗଜାନନ\nମଙ୍ଗଳ ଯୋଗେଶ୍ୱର ପରମାନନ୍ଦ ପାର୍ବତୀନନ୍ଦନ ।୨ ।"
      assert(texts(7155).any? { |text| text.include?("ଶ୍ରୀ କପିଳେଶ୍ୱର ମହାରଜା ।୫ । (କପିଳେନ୍ଦ୍ର)") },
             "the praise of Kapilendra Deva, with the edition's bracketed tag after the number")
      assert_equal "Sāraḷā Dāsa", sarala.metadata["author"]
      assert_equal "epic", sarala.metadata.dig("facets", "genre", "value")
    end

    def test_the_critical_apparatus_never_reaches_a_passage
      sarala = doc(7155)
      assert_operator sarala.metadata["apparatus_lines"], :>, 100
      refute(texts(7155).any? { |text| text.match?(/^[୦-୯]/) }, "no note line (they open with a numeral)")
      refute(texts(7155).any? { |text| text.include?("ଅକୁଳିଆ ଯୋଗୀ ସେ କାହିଂ ତାର କୁଳଗୋତ୍ର") }, "a variant after the rule")
      refute(texts(7155).any? { |text| text.include?("ଜୟତୁ ସ୍ୱାମୀ ଜଗତ ମୋହନ ବାସୁଦେବ") }, "an added reading")
      assert_includes texts(7155), "ପିତାର ବଚନ ଯେ ଶୁଣିଣ ଧବଳାଙ୍ଗୀ\nବାହୁଡିଣ ଆସି ଦେବୀ ବସିଲାକ ବେଗି ।୪୬ ।",
                      "the verse right after an apparatus block is whole"
    end

    def test_verses_close_at_the_marks_each_page_uses
      assert_includes texts(1868), "ନମସ୍ତେ କମଳା ମାଗୋ ଅତି ଦୟାବତୀ ।\nସ୍ଥାବର ଜଙ୍ଗମ କୀଟ ଆଦି ପାଳୁ ନିତି ।୨।"
      assert_equal "ଯେ ଯାହାର ବାଞ୍ଛା ପୂରୋଇବି ଏହିକ୍ଷଣି । ଭରତ ବୋଲଇ ମୁନିଙ୍କର ବୋଲ ଶୂଣି ॥", texts(10_693)[1]
      assert_equal "ଦୀନବନ୍ଧୁ ଦଇତାରୀ ଦୁଃଖ ନଗଲା ମୋହରି ।\nହେଲ କି ନିଷ୍ଠୁର ଚିତ୍ତ ନୀଳାଚଳେ ବିଜେ କରି ।।", texts(3971).first,
                   "the song's title keyed inside its poem is its heading, never a passage"
      assert_equal "ଅନାଥର ନାଥ ନୀଳଗିରି ନାଥ\nଜଗନ୍ନାଥ ନାମ ନୀଳାଚଳେ ।", texts(5585)[1]
      odia = doc(11_624).passages.reject { |passage| passage.annotations["section"] == "ମଙ୍ଗଳାଚରଣ" }
      assert_operator odia.size, :>=, 20
      assert(odia.all? { |passage| passage.text.lines.size <= 2 }, "the Harivaṃśa's single-danda couplets")
    end

    def test_a_couplet_parted_by_a_blank_line_stays_one_verse
      manabodha = texts(2547)
      assert manabodha.first.start_with?("କହଇ ମନ ଆରେ ମୋ ବୋଲ କର ।\nକଳା ଶ୍ରୀମୁଖ")
      assert manabodha.first.end_with?("।। ୦୧ ।।")
      assert_equal "transcribed from the scan Typical selections from Oriya literature.pdf",
                   doc(2547).metadata["edition"]
    end

    def test_headings_ride_the_section_annotation
      bhagabata = doc(74)
      assert_equal "ପ୍ରଥମ ଅଧ୍ୟାୟ", bhagabata.passages.first.annotations["section"]
      assert_equal "ନମଇଁ ନୃସିଂହ ଚରଣ । ଅନାଦି ପରମ କାରଣ ॥ ୧", bhagabata.passages.first.text
      assert_equal "ଓଡ଼ିଆ ଭାଗବତ", bhagabata.metadata["work"]
    end

    def test_dates_are_composition_windows_inside_the_middle_odia_band
      date = doc(7155).metadata["date"]
      assert_equal [1435, 1467, "composition"], date.values_at("not_before", "not_after", "class")
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["or-wikisource"]
      Nabu::Adapters::OrWikisource::POETS.each do |key, poet|
        assert_operator poet.date["not_before"], :>=, 1300, key
        assert_operator poet.date["not_after"], :<=, 1850, key
        assert_equal "composition", poet.date["class"], key
      end
    end

    def test_every_genre_label_is_folded
      folded = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__))
                   .dig("sources", "or-wikisource", "map")
      Nabu::Adapters::OrWikisource::WORKS.map(&:genre).uniq.each do |genre|
        assert folded.key?(genre), "#{genre} not folded"
      end
    end

    def test_the_read_is_declared_for_the_run_register
      assert_equal({ requests: 255, delay: 3.0 }, Nabu::Adapters::OrWikisource.fetch_declaration)
    end

    def test_a_revisions_batch_follows_the_apis_continuation
      first = { "pageid" => 1, "ns" => 0, "title" => "A",
                "revisions" => [{ "revid" => 11, "timestamp" => "t", "slots" => { "main" => { "*" => "a" } } }] }
      second = { "pageid" => 2, "ns" => 0, "title" => "B" }
      stub_request(:get, /#{Regexp.escape(API)}.*prop=revisions/).to_return(
        { body: JSON.generate("continue" => { "rvcontinue" => "2|22", "continue" => "||" },
                              "query" => { "pages" => { "1" => first, "2" => second } }) },
        { body: JSON.generate("query" => { "pages" => {
                                "1" => first.except("revisions"),
                                "2" => second.merge("revisions" => [{ "revid" => 22, "timestamp" => "t",
                                                                      "slots" => { "main" => { "*" => "b" } } }])
                              } }) }
      )
      pages = Nabu::Adapters::OrWikisource.new(delay: 0).send(:revisions_payload, %w[A B])
      assert_equal({ "A" => 11, "B" => 22 }, pages.to_h { |page| [page["title"], page.dig("revisions", 0, "revid")] })
      assert_requested(:get, /rvcontinue=2%7C22/, times: 1)
    end
  end
end
