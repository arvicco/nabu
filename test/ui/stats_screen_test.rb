# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

module UI
  # The Statistics screen of Nabu Server (collocates, keywords, a
  # frequency list and a word by century) and the Sign by sign screen
  # (ATF read through the sign list): their routes pass the reader's
  # arguments of each tool and nothing else, and app.js (under the minimal
  # document of test/ui/stats_harness.js) draws each panel from the REAL
  # answers of the tools the routes call — the counts the commands print,
  # each word a link to the screen that reads it further, the sign list's
  # licence and the text's licence shown.
  class StatsScreenTest < Minitest::Test
    include StoreTestDB

    HARNESS = File.expand_path("stats_harness.js", __dir__)
    PUBLIC = Nabu::UI::App::PUBLIC_DIR
    APP_JS = File.join(PUBLIC, "app.js")
    Request = Nabu::MCP::HttpTransport::Request
    SIGN_LIST = Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"))

    # A tool table that records every call and answers a canned result.
    class RecordingTools
      attr_reader :calls

      def initialize = @calls = []

      def call(name, arguments)
        @calls << [name, arguments]
        { content: [{ type: "text", text: JSON.generate({ "ok" => 1 }) }], isError: false }
      end
    end

    def post(app, path, payload)
      app.call(Request.new(verb: "POST", path: path, body: JSON.generate(payload),
                           headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" }))
    end

    def read(name) = File.read(File.join(PUBLIC, name), encoding: Encoding::UTF_8)

    # -- the routes -------------------------------------------------------------------

    def test_each_route_passes_the_readers_arguments_to_its_tool
      tools = RecordingTools.new
      app = Nabu::UI::App.new(tools: tools, port: 8790)
      asked = {
        "/api/collocates" => { "lemma" => "hostis", "lang" => "lat", "window" => 5, "words" => true,
                               "measure" => "ll", "source" => "perseus", "from" => -100, "to" => 100,
                               "tier" => "all", "min" => 3, "limit" => 20, "with" => "miles" },
        "/api/keywords" => { "lang" => "lat", "century" => 1, "against" => -1, "against_lang" => "lat",
                             "source" => "a", "against_source" => "b", "lemma_tier" => "gold", "min" => 5,
                             "min_ratio" => 1.5, "all_words" => true, "limit" => 20 },
        "/api/freq" => { "lang" => "grc", "source" => "x", "lemma" => true, "century" => -4, "tier" => "core",
                         "lemma_tier" => "gold", "seed" => 2, "limit" => 30, "urn" => "urn:x" },
        "/api/signs" => { "text" => "lugal-e", "lang" => "sux", "dialect" => "etcsl", "max_lines" => 40 }
      }
      asked.each { |path, args| assert_equal 200, post(app, path, args).status, path }
      assert_equal 200, post(app, "/api/century", { "query" => "arma", "lang" => "lat", "tier" => "all",
                                                    "from" => -100, "to" => 100, "place" => "Roma" }).status

      assert_equal %w[nabu_collocates nabu_keywords nabu_freq nabu_signs nabu_concord], tools.calls.map(&:first)
      asked.values.each_with_index { |args, i| assert_equal args, tools.calls[i].last }
      assert_equal true, tools.calls.last.last.fetch("by_century"), "the century route asks for the table"
    end

    def test_the_routes_refuse_what_a_reader_does_not_choose
      app = Nabu::UI::App.new(tools: RecordingTools.new, port: 8790)
      {
        "/api/collocates" => "include_restricted", "/api/keywords" => "include_restricted",
        "/api/freq" => "include_restricted", "/api/signs" => "include_restricted",
        "/api/century" => "by_century"
      }.each do |path, switch|
        response = post(app, path, { switch => true })
        assert_equal 400, response.status, "#{path} refuses #{switch}"
        assert_match(/#{switch}/, JSON.parse(response.body).fetch("error"))
      end
    end

    # -- the wiring -------------------------------------------------------------------

    def test_both_screens_are_in_the_navigation_and_the_router
      html = read("index.html")
      assert_includes html, '<a href="#stats" data-screen="stats">Statistics</a>'
      assert_includes html, '<a href="#signs" data-screen="signs">Sign by sign</a>'
      js = read("app.js")
      assert_includes js, 'case "stats": return statsScreen(params);'
      assert_includes js, 'case "signs": return signsScreen(params);'
      names = js[/const SCREEN_NAMES = \{.*?\};/m]
      assert_includes names, 'stats: "Statistics"'
      assert_includes names, 'signs: "Sign by sign"'
    end

    # -- the panels, drawn from the tools' real answers ----------------------------------

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      seed
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, sign_list: SIGN_LIST)
    end

    def teardown
      @fulltext.disconnect
    end

    # One Greek document of four verses, lemmatized: λόγος in three, θεός
    # in two, καί in four; and the lemma rollup of two centuries.
    def seed
      source = Nabu::Store::Source.create(slug: "texts", name: "T", adapter_class: "X", license_class: "open",
                                          enabled: true)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:t:doc", title: "doc", language: "grc",
                                         content_sha256: "x", revision: 1)
      [%w[λόγος καί], %w[λόγος θεός καί], %w[λόγος καί], %w[θεός καί καί]].each_with_index do |words, i|
        tokens = words.map { |word| { "lemma" => word, "form" => word } }
        Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:t:doc:#{i + 1}", sequence: i + 1, language: "grc",
                                    text: words.join(" "),
                                    text_normalized: Nabu::Normalize.search_form(words.join(" "), language: "grc"),
                                    annotations_json: JSON.generate({ "tokens" => tokens }),
                                    content_sha_raw: "x", revision: 1)
      end
      @catalog[:document_axes].insert(document_id: doc.id, not_before: -350, not_after: -320, precision: "range",
                                      axis_source: "texts")
      { -4 => [1_000, { "δικαστησ" => 40, "και" => 100 }],
        2 => [4_000, { "δικαστησ" => 4, "και" => 400, "ιατροσ" => 50 }] }.each do |century, (size, cells)|
        @catalog[:lemma_denominators].insert(language: "grc", century: century, basis: "composition",
                                             grade: "silver", source_id: source.id, attestations: size)
        cells.each do |lemma, count|
          @catalog[:lemma_rollup].insert(lemma: lemma, language: "grc", century: century, basis: "composition",
                                         grade: "silver", source_id: source.id, occurrences: count, documents: 1)
        end
      end
    end

    def answer(tool, args)
      result = @tools.call(tool, args)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def drawn
      @drawn ||= begin
        answers = {
          freq: [answer("nabu_freq", { "urn" => "urn:t:doc" }), { "panel" => "freq", "urn" => "urn:t:doc" }],
          freq_lemmas: [answer("nabu_freq", { "urn" => "urn:t:doc", "lemma" => true }),
                        { "panel" => "freq", "urn" => "urn:t:doc", "lemma" => "1" }],
          keywords: [answer("nabu_keywords", { "lang" => "grc", "century" => -4, "against" => 2, "min" => 1 }),
                     { "panel" => "keywords", "lang" => "grc" }],
          collocates: [answer("nabu_collocates", { "lemma" => "λόγος", "lang" => "grc", "min" => 1 }),
                       { "panel" => "collocates", "w" => "λόγος", "lang" => "grc" }],
          lines: [answer("nabu_collocates", { "lemma" => "λόγος", "lang" => "grc", "with" => "θεός" }),
                  { "panel" => "collocates", "w" => "λόγος", "lang" => "grc", "with" => "θεός" }],
          century: [answer("nabu_concord", { "query" => "λογος", "by_century" => true }),
                    { "panel" => "century", "q" => "λογος" }],
          signs: [answer("nabu_signs", { "text" => "lugal-e {d}en-lil2-ra\nx szesz" }), { "q" => "lugal-e" }]
        }
        Dir.mktmpdir("nabu-stats") do |dir|
          path = File.join(dir, "answers.json")
          File.write(path, JSON.generate(answers))
          out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
          assert status.success?, "the harness ran app.js: #{err}"
          JSON.parse(out)
        end
      end
    end

    def hrefs(panel) = drawn.fetch(panel).fetch("links").map { |link| link.fetch("href") }

    def test_the_frequency_list_prints_counts_and_rates_and_searches_each_word
      freq = drawn.fetch("freq")
      assert_includes freq.fetch("headers"), "Count"
      assert_includes freq.fetch("headers"), "Per million"
      assert_match(/καί?\s*5\s*/, freq.fetch("text"), "καί counted five times")
      assert(hrefs("freq").any? { |href| href.start_with?("#search?q=") }, "a word opens a search")
      lemmas = drawn.fetch("freq_lemmas")
      assert(hrefs("freq_lemmas").any? { |href| href.start_with?("#lemma?w=") }, "a lemma opens its page")
      assert_includes lemmas.fetch("text"), "λόγος"
    end

    def test_keywords_name_both_subcorpora_and_print_the_measures
      keywords = drawn.fetch("keywords")
      assert_includes keywords.fetch("text"), "4th c. BCE"
      assert_includes keywords.fetch("text"), "2nd c. CE"
      ["In A", "In B", "G²", "Log ratio"].each { |head| assert_includes keywords.fetch("headers"), head }
      assert_includes keywords.fetch("text"), "δικαστησ"
    end

    def test_collocates_print_together_and_score_and_list_the_shared_passages
      collocates = drawn.fetch("collocates")
      assert_includes collocates.fetch("headers"), "logDice"
      assert_includes collocates.fetch("text"), "θεός"
      assert(hrefs("collocates").any? { |href| href.include?("with=") }, "a collocate lists the passages of both")
      lines = drawn.fetch("lines")
      assert_includes hrefs("lines"), "#read?urn=#{CGI.escape('urn:t:doc:2')}"
      assert_includes lines.fetch("text"), "open", "each passage shows its licence class"
    end

    def test_a_word_by_century_counts_the_dated_documents_and_opens_the_concordance
      century = drawn.fetch("century")
      assert_includes century.fetch("headers"), "Documents"
      assert_includes century.fetch("text"), "4th c. BCE"
      assert_includes hrefs("century"), "#concord?q=#{CGI.escape('λογος')}"
    end

    def test_sign_by_sign_links_each_sign_to_its_card_and_names_the_sign_list
      signs = drawn.fetch("signs")
      assert_includes hrefs("signs"), "#sign?q=#{CGI.escape('ŠEŠ')}"
      assert_includes signs.fetch("text"), "𒋀", "the glyph is drawn from its code point"
      assert_includes signs.fetch("text"), "broken"
      assert_includes signs.fetch("text"), "determinative"
      assert_match(/Oracc Sign List|osl/, signs.fetch("text"))
    end
  end
end
