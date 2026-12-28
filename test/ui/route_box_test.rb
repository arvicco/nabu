# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

module UI
  # The one box of Nabu Server: the route /api/route answers the reference
  # reader's decision (screen, args, took_as, also) from the REAL tool
  # table, the header of every screen carries the box, and the page draws
  # the line "Took … as …" with the other readings as links (app.js under
  # test/ui/cards_harness.js) — the page follows the server's decision,
  # never makes one.
  class RouteBoxTest < Minitest::Test
    include StoreTestDB

    HARNESS = File.expand_path("cards_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
    INDEX = File.join(Nabu::UI::App::PUBLIC_DIR, "index.html")
    MATT = "urn:nabu:sblgnt:matt"
    Request = Nabu::MCP::HttpTransport::Request

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      nt = Nabu::Store::Source.create(slug: "sblgnt", name: "SBL Greek New Testament", adapter_class: "TestAdapter",
                                      license_class: "attribution", enabled: true)
      document(nt, MATT, "Matthew", "grc", %w[19.28 19.29])
      document(nt, "urn:nabu:sblgnt:mark", "Mark", "grc", %w[1.1])
      document(nt, "urn:nabu:other:mark", "Mark", "grc", %w[1.1])
      shelf = @catalog[:dictionaries].insert(source_id: nt.id, slug: "lsj", title: "LSJ", language: "grc")
      @catalog[:dictionary_entries].insert(dictionary_id: shelf, urn: "urn:nabu:dict:lsj:menis", entry_id: "menis",
                                           key_raw: "μῆνις", headword: "μῆνις", headword_folded: "μηνισ",
                                           body: "wrath", content_sha256: "x")
      @catalog[:place_index].insert(gazetteer: "pleiades", place_id: "736983", title: "Oxyrhynchus",
                                    place_types_json: "[]", time_periods_json: "[]", position: 0)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext,
                                    lects: Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects")),
                                    sign_list: Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"),
                                                                             "osl.asl")))
      @app = Nabu::UI::App.new(tools: @tools, port: 8790)
    end

    def teardown
      @fulltext.disconnect
    end

    def document(source, urn, title, language, citations)
      id = @catalog[:documents].insert(source_id: source.id, urn: urn, title: title, language: language,
                                       content_sha256: "x", revision: 1, withdrawn: false)
      citations.each_with_index do |citation, i|
        @catalog[:passages].insert(document_id: id, urn: "#{urn}:#{citation}", sequence: i, language: language,
                                   text: "t", text_normalized: "t", annotations_json: "{}", content_sha_raw: "x",
                                   revision: 1, withdrawn: false)
      end
    end

    def post(payload)
      request = Request.new(verb: "POST", path: "/api/route", body: JSON.generate(payload),
                            headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
      @app.call(request)
    end

    def routed(query)
      response = post({ "query" => query })
      assert_equal 200, response.status
      body = JSON.parse(response.body)
      assert body.fetch("ok"), body["note"]
      body.fetch("data")
    end

    # -- the route ------------------------------------------------------------

    def test_each_kind_of_input_is_sent_to_its_screen
      {
        "#{MATT}:19.28" => ["read", { "urn" => "#{MATT}:19.28" }],
        "Matthew 19.28" => ["read", { "urn" => "#{MATT}:19.28" }],
        "μῆνις" => ["define", { "w" => "μῆνις" }],
        "𒀭" => ["sign", { "q" => "𒀭" }],
        "U+1202D" => ["sign", { "q" => "U+1202D" }],
        "MIN" => ["sign", { "q" => "MIN" }],
        "Oxyrhynchus" => ["place", { "q" => "Oxyrhynchus" }],
        "sblgnt" => ["source", { "slug" => "sblgnt" }],
        "grc" => ["language", { "code" => "grc" }],
        "Ancient Greek" => ["language", { "code" => "grc" }],
        "zzyzx" => ["search", { "q" => "zzyzx" }],
        "wrath of Achilles" => ["search", { "q" => "wrath of Achilles" }]
      }.each do |query, (screen, args)|
        route = routed(query).fetch("route")
        assert_equal [screen, args], route.values_at("screen", "args"), query
        refute_empty route.fetch("took_as"), query
      end
    end

    def test_every_reading_carries_its_command_and_the_answer_its_own
      data = routed("μῆνις")
      assert_equal "nabu clarify μῆνις", data.fetch("command")
      route = data.fetch("route")
      assert_match(/\Anabu define μῆνις/, route.fetch("command"))
      assert_equal([["search", "as a search"]], route.fetch("also").map { |c| c.values_at("screen", "label") })
      # The line the search screen shows: it asks for twenty hits.
      assert_equal "nabu search μῆνις --limit 20", route.fetch("also").first.fetch("command")
    end

    def test_an_ambiguous_input_chooses_nothing_and_offers_each_reading
      route = routed("Mark 1.1").fetch("route")
      assert_nil route.fetch("screen"), "two texts hold Mark 1.1: never a silent pick"
      assert_nil route.fetch("command")
      assert_equal ["urn:nabu:other:mark:1.1", "urn:nabu:sblgnt:mark:1.1"],
                   route.fetch("also").map { |c| c.dig("args", "urn") }.sort
    end

    def test_an_empty_input_is_refused_in_words_a_page_can_show
      body = JSON.parse(post({ "query" => " " }).body)
      refute body.fetch("ok")
      assert_match(/give something to look up/, body.fetch("note"))
      refute_match(/nabu_/, body.fetch("note"))
    end

    def test_the_route_takes_only_the_input
      response = post({ "query" => "μῆνις", "include_restricted" => true })
      assert_equal 400, response.status
    end

    def test_the_route_answers_inside_its_budget
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      %w[μῆνις Oxyrhynchus 𒀭].each { |query| routed(query) }
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2
    end

    # -- the page -------------------------------------------------------------

    def test_the_header_of_every_screen_carries_the_box_and_the_page_follows_the_route
      html = File.read(INDEX)
      header = html[%r{<header class="top">.*?</header>}m]
      assert_match(/<form id="box" class="box" role="search"/, header)
      assert_match(/<input [^>]*aria-label="Look up anything"/, header)
      js = File.read(APP_JS)
      assert_includes js, 'case "go": return goScreen(params);'
      assert_includes js, 'api("route", { query: q })'
      assert_includes js, "location.replace(route(decision.screen, decision.args))"
    end

    def test_the_page_says_what_it_took_the_input_for_and_links_the_other_readings
      drawn = draw("word" => { "q" => "μῆνις", "route" => routed("μῆνις").fetch("route") },
                   "citation" => { "q" => "Mark 1.1", "route" => routed("Mark 1.1").fetch("route") })
      line = drawn.dig("word", "line")
      assert_equal "Took μῆνις as a word the dictionaries hold. Also: as a search", line.fetch("text")
      assert_equal(["#search?q=%CE%BC%E1%BF%86%CE%BD%CE%B9%CF%82"], line.fetch("links").map { |l| l["href"] })
      choices = drawn.dig("citation", "choices")
      assert_equal 2, choices.fetch("links").size
      assert(choices.fetch("links").all? { |link| link["href"].start_with?("#read?urn=") })
      assert_includes choices.fetch("text"), "— Read"
    end

    def draw(routes)
      Dir.mktmpdir("nabu-box") do |dir|
        path = File.join(dir, "answers.json")
        File.write(path, JSON.generate({ "routes" => routes }))
        out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
        assert status.success?, "the harness ran app.js: #{err}"
        JSON.parse(out).fetch("routes")
      end
    end
  end
end
