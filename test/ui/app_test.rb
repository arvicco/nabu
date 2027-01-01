# frozen_string_literal: true

require "test_helper"
require "json"

module UI
  # Nabu::UI::App — the request handler behind `nabu server`: the pages,
  # the four JSON endpoints over the assistants' tool table, and the
  # guards (Host, Origin, path escape, argument allowlist, read-only
  # verbs). Driven with plain Request values, as HttpServer hands them
  # over; the endpoint tests run the REAL tool table over an in-memory
  # catalog and fulltext index.
  class AppTest < Minitest::Test
    include StoreTestDB

    Request = Nabu::MCP::HttpTransport::Request

    # A tool table that records every call and answers a canned result.
    class RecordingTools
      attr_reader :calls

      def initialize(result = nil)
        @calls = []
        @result = result || { content: [{ type: "text", text: JSON.generate({ "ok" => 1 }) }], isError: false }
      end

      def call(name, arguments)
        @calls << [name, arguments]
        @result
      end
    end

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def app(tools: RecordingTools.new, **)
      Nabu::UI::App.new(tools: tools, port: 8790, **)
    end

    def get(path, host: "127.0.0.1:8790", headers: {})
      Request.new(verb: "GET", path: path, headers: { "host" => host }.merge(headers), body: "")
    end

    def post(path, payload, host: "127.0.0.1:8790", headers: {})
      body = payload.is_a?(String) ? payload : JSON.generate(payload)
      Request.new(verb: "POST", path: path, body: body,
                  headers: { "host" => host, "content-type" => "application/json" }.merge(headers))
    end

    def json_body(response)
      JSON.parse(response.body)
    end

    # -- the warm-up -----------------------------------------------------------

    # A server's first answer opened the stores and filled the tool table's
    # memos on the reader's time; the warm-up does it at start, on each
    # table, with the calls the first screens make.
    def test_the_warm_up_calls_each_table_once_with_the_first_screens_calls
      tools = RecordingTools.new
      slow = RecordingTools.new
      app(tools: tools, slow_tools: slow).warm_up!
      assert_equal Nabu::UI::App::WARM_UP_CALLS.map(&:first), tools.calls.map(&:first)
      assert_includes tools.calls.map(&:first), "nabu_search"
      assert_includes tools.calls.map(&:first), "nabu_concord"
      assert_equal ["nabu_parallels"], slow.calls.map(&:first), "the slow table opens its handles too"
    end

    # A warm-up that fails is said in one line and never stops the server.
    def test_a_failing_warm_up_is_reported_and_swallowed
      failing = Class.new do
        def call(_name, _arguments) = raise(Nabu::Error, "no catalog")
      end
      log = StringIO.new
      app(tools: failing.new).warm_up!(log: log)
      assert_match(/warm-up skipped: no catalog/, log.string)
    end

    # -- the pages -------------------------------------------------------------

    def test_root_serves_the_page_titled_nabu_server
      response = app.call(get("/"))

      assert_equal 200, response.status
      assert_match %r{\Atext/html}, response.headers["Content-Type"]
      assert_includes response.body, "<title>Nabu Server</title>"
    end

    def test_the_stylesheet_and_the_script_are_served_with_their_types
      assert_match %r{\Atext/css}, app.call(get("/app.css")).headers["Content-Type"]
      assert_match %r{\Atext/javascript}, app.call(get("/app.js")).headers["Content-Type"]
    end

    def test_every_answer_forbids_fetching_from_elsewhere
      %w[/ /app.js /nowhere].each do |path|
        csp = app.call(get(path)).headers["Content-Security-Policy"]
        assert_equal "default-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'", csp, path
      end
      assert_equal "nosniff", app.call(get("/")).headers["X-Content-Type-Options"]
    end

    def test_unknown_paths_are_not_found
      assert_equal 404, app.call(get("/admin")).status
      assert_equal 404, app.call(post("/api/sync", {})).status
      assert_equal 404, app.call(post("/api/rebuild", {})).status, "only the reading endpoints exist"
    end

    def test_a_path_that_leaves_the_asset_folder_is_refused
      ["/../app.rb", "/%2e%2e/app.rb", "/..%2fapp.rb", "/public/../app.rb", "//etc/passwd"].each do |path|
        response = app.call(get(path))
        assert_includes [403, 404], response.status, path
        refute_includes response.body, "frozen_string_literal", path
      end
    end

    # -- the guards ------------------------------------------------------------

    def test_a_foreign_host_header_is_refused
      %w[evil.example evil.example:8790].each do |host|
        assert_equal 403, app.call(get("/", host: host)).status, host
      end
      assert_equal 403, app.call(Request.new(verb: "GET", path: "/", headers: {}, body: "")).status,
                   "a request without Host is refused too"
      assert_equal 200, app.call(get("/", host: "localhost:8790")).status
      assert_equal 200, app.call(get("/", host: "[::1]:8790")).status
    end

    def test_a_foreign_origin_is_refused_and_the_own_origin_passes
      tools = RecordingTools.new
      server = app(tools: tools)
      refused = server.call(post("/api/search", { "query" => "x" }, headers: { "origin" => "https://evil.example" }))
      assert_equal 403, refused.status
      other_port = server.call(post("/api/search", { "query" => "x" },
                                    headers: { "origin" => "http://127.0.0.1:9999" }))
      assert_equal 403, other_port.status, "another local server's page is another origin"
      assert_empty tools.calls

      ok = server.call(post("/api/search", { "query" => "x" }, headers: { "origin" => "http://localhost:8790" }))
      assert_equal 200, ok.status
    end

    def test_an_open_bind_skips_the_host_check_but_keeps_the_origin_check
      server = app(allowed_hosts: nil)
      assert_equal 200, server.call(get("/", host: "192.168.1.5:8790")).status
      assert_equal 403, server.call(post("/api/search", { "query" => "x" },
                                         headers: { "origin" => "https://evil.example" })).status
    end

    def test_only_get_and_post_are_answered
      %w[PUT DELETE PATCH].each do |verb|
        response = app.call(Request.new(verb: verb, path: "/api/search", headers: { "host" => "localhost" }, body: ""))
        assert_equal 405, response.status, verb
      end
      assert_equal 405, app.call(get("/api/search")).status, "the endpoints take POST"
      assert_equal 405, app.call(post("/", {})).status, "the pages take GET"
    end

    def test_include_restricted_is_never_forwarded
      tools = RecordingTools.new
      server = app(tools: tools)
      %w[search show define char].each do |endpoint|
        response = server.call(post("/api/#{endpoint}", { "query" => "x", "include_restricted" => true }))
        assert_equal 400, response.status, endpoint
        assert_match(/include_restricted/, json_body(response).fetch("error"))
      end
      assert_empty tools.calls, "a refused request never reaches the tool table"
    end

    def test_arguments_outside_the_allowlist_are_refused
      tools = RecordingTools.new
      response = app(tools: tools).call(post("/api/search", { "query" => "x", "similar_to" => "urn:x" }))
      assert_equal 400, response.status
      assert_match(/similar_to/, json_body(response).fetch("error"))
      assert_empty tools.calls
    end

    # The read screen's window passes; the show tool's other switches
    # (segmented, senses) are not the page's and stay refused.
    def test_show_takes_context_and_refuses_the_other_show_switches
      tools = RecordingTools.new
      server = app(tools: tools)
      assert_equal 200, server.call(post("/api/show", { "urn" => "urn:x:1", "context" => 8 })).status
      %w[segmented senses].each do |switch|
        response = server.call(post("/api/show", { "urn" => "urn:x:1", switch => true }))
        assert_equal 400, response.status, switch
        assert_match(/#{switch}/, json_body(response).fetch("error"))
      end
      assert_equal [["nabu_show", { "urn" => "urn:x:1", "context" => 8 }]], tools.calls
    end

    def test_a_body_that_is_not_a_json_object_is_refused
      assert_equal 400, app.call(post("/api/search", "not json")).status
      assert_equal 400, app.call(post("/api/search", "[1,2]")).status
      wrong_type = Request.new(verb: "POST", path: "/api/search", body: "{}",
                               headers: { "host" => "localhost", "content-type" => "text/plain" })
      assert_equal 415, app.call(wrong_type).status
    end

    def test_each_endpoint_calls_its_tool_with_the_allowed_arguments
      tools = RecordingTools.new
      server = app(tools: tools)
      server.call(post("/api/search", { "query" => "μῆνιν", "lang" => "grc", "limit" => 20 }))
      server.call(post("/api/show", { "urn" => "urn:x:1", "parallel" => true }))
      server.call(post("/api/define", { "lemma" => "λόγος", "lang" => "grc" }))
      server.call(post("/api/char", { "query" => "𓋹" }))

      assert_equal [
        ["nabu_search", { "total" => true, "query" => "μῆνιν", "lang" => "grc", "limit" => 20 }],
        ["nabu_show", { "urn" => "urn:x:1", "parallel" => true }],
        ["nabu_define", { "lemma" => "λόγος", "lang" => "grc" }],
        ["nabu_char", { "query" => "𓋹" }]
      ], tools.calls
    end

    # The exact and whole-word filters refuse a total (as the command line
    # refuses the pair), so the page's default total does not ride beside
    # them; a total the caller asks for is passed on and refused honestly.
    def test_the_search_page_asks_no_default_total_beside_exact_or_word
      tools = RecordingTools.new
      server = app(tools: tools)
      server.call(post("/api/search", { "query" => "geardagum", "exact" => true }))
      server.call(post("/api/search", { "query" => "geardagum", "word" => true }))
      server.call(post("/api/search", { "query" => "geardagum", "word" => true, "total" => true }))

      assert_equal [
        ["nabu_search", { "query" => "geardagum", "exact" => true }],
        ["nabu_search", { "query" => "geardagum", "word" => true }],
        ["nabu_search", { "query" => "geardagum", "word" => true, "total" => true }]
      ], tools.calls
    end

    # The browse routes: a source's documents, and an author's works
    # through the same list tool; a search page pages on and carries its
    # total unless asked not to.
    def test_the_browse_routes_and_the_search_page
      tools = RecordingTools.new
      server = app(tools: tools)
      server.call(post("/api/list", { "source" => "sblgnt", "limit" => 50 }))
      server.call(post("/api/works", { "author" => "Vergil" }))
      server.call(post("/api/search", { "query" => "arma", "offset" => 5, "total" => false }))

      assert_equal [
        ["nabu_list", { "source" => "sblgnt", "limit" => 50 }],
        ["nabu_list", { "browse" => "works", "author" => "Vergil" }],
        ["nabu_search", { "total" => false, "query" => "arma", "offset" => 5 }]
      ], tools.calls
      assert_equal 400, server.call(post("/api/works", { "browse" => "authors" })).status
    end

    # The status route: one source's row (the source card's status line),
    # or the whole census; nothing else passes.
    def test_the_status_route_takes_a_source_only
      tools = RecordingTools.new
      server = app(tools: tools)
      server.call(post("/api/status", { "source" => "sblgnt" }))
      server.call(post("/api/status", {}))

      assert_equal [["nabu_status", { "source" => "sblgnt" }], ["nabu_status", {}]], tools.calls
      assert_equal 400, server.call(post("/api/status", { "include_restricted" => true })).status
    end

    # The person card and the kind census have routes over their tools,
    # and the census arguments of the other tools pass on theirs.
    def test_the_person_kind_and_census_routes_pass_their_tool_arguments
      tools = RecordingTools.new
      server = app(tools: tools)
      server.call(post("/api/person", { "name" => "王安石", "limit" => 5 }))
      server.call(post("/api/kind", { "unmapped" => true }))
      server.call(post("/api/status", { "tier" => "print" }))
      server.call(post("/api/language", { "code" => "lat", "curve" => true }))
      server.call(post("/api/list", { "browse" => "loans", "source" => "cs", "loans" => "grc" }))
      server.call(post("/api/concord", { "sense" => "finger", "fold" => true }))

      assert_equal(%w[nabu_person nabu_kind nabu_status nabu_language nabu_list nabu_concord],
                   tools.calls.map(&:first))
      assert_equal({ "name" => "王安石", "limit" => 5 }, tools.calls.first.last)
      assert_equal 400, server.call(post("/api/person", { "include_restricted" => true })).status
    end

    # The dated route is the vocabulary tool's table by century (`nabu
    # vocab --by-century`): it asks for the table itself and passes the
    # filters that table composes with, a licence class among them.
    def test_the_dated_route_asks_the_vocabulary_tool_for_its_table
      tools = RecordingTools.new
      server = app(tools: tools)
      server.call(post("/api/dated", {}))
      server.call(post("/api/dated", { "query" => "arma", "lang" => "lat", "license" => "open", "tier" => "all" }))

      assert_equal [["nabu_vocab", { "by_century" => true }],
                    ["nabu_vocab", { "by_century" => true, "query" => "arma", "lang" => "lat", "license" => "open",
                                     "tier" => "all" }]], tools.calls
      assert_equal 400, server.call(post("/api/dated", { "urn" => "urn:x" })).status
    end

    # The search screen's controls: the words or a lemma, the part of the
    # library, a century, a kind of text, a place, and a plain count.
    def test_search_takes_the_screens_controls
      tools = RecordingTools.new
      server = app(tools: tools)
      args = { "lemma" => "pietas", "lang" => "lat:cla", "tier" => "all", "century" => -1, "kind" => "letter",
               "place" => "Sippar", "count" => true }
      assert_equal 200, server.call(post("/api/search", args)).status
      assert_equal [["nabu_search", args]], tools.calls
    end

    # The Text choice of Search and Concordance travels as the tools'
    # `quality`; the routes carry it (a refused argument would answer 400).
    def test_search_and_concordance_carry_the_text_quality_choice
      tools = RecordingTools.new
      server = app(tools: tools)
      search = { "query" => "arma", "quality" => "edited,transcribed", "limit" => 20 }
      concord = { "query" => "arma", "quality" => "edited", "limit" => 25 }

      assert_equal 200, server.call(post("/api/search", search)).status
      assert_equal 200, server.call(post("/api/concord", concord)).status
      assert_equal [["nabu_search", search.merge("total" => true)], ["nabu_concord", concord]], tools.calls
    end

    # Bad input is answered with an error key and a 200 or 4xx, never a
    # 5xx: a refused argument, and a fault inside a tool.
    def test_bad_input_carries_an_error_and_no_server_failure
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
      response = app(tools: tools).call(post("/api/search", { "query" => "μῆνιν", "limit" => "many" }))

      assert_equal 200, response.status
      assert_match(/limit must be a whole number/, json_body(response).fetch("error"))
      broken = Nabu::MCP::Tools.new(catalog: -> { raise NoMethodError, "boom" }, fulltext: nil)
      response = app(tools: broken).call(post("/api/list", { "source" => "sblgnt" }))

      assert_equal 200, response.status
      assert_equal "nabu_list failed: boom", json_body(response).fetch("error")
    end

    # The sign screen passes its qualifier and the reading list's page and
    # tone; nothing else.
    def test_char_takes_the_qualifier_and_the_reading_page
      tools = RecordingTools.new
      server = app(tools: tools)
      args = { "query" => "qi", "as" => "han-reading", "limit" => 60, "offset" => 60, "tone" => 4 }
      assert_equal 200, server.call(post("/api/char", args)).status
      assert_equal [["nabu_char", args]], tools.calls
      assert_equal 400, server.call(post("/api/char", { "query" => "qi", "long" => true })).status
    end

    # The concordance screen passes the reader's arguments of nabu_concord
    # (the words or a lemma, language, source, date window, place, kind of
    # text, part of the library, order, how many and from where, and the
    # count by century the Search screen draws) and nothing else: no
    # restricted classes, no sample, no serialized export, no licence switch.
    def test_concord_takes_the_readers_arguments_and_refuses_the_rest
      tools = RecordingTools.new
      server = app(tools: tools)
      args = { "query" => "arma", "lang" => "lat", "source" => "perseus", "from" => -50, "to" => 50,
               "century" => -1, "place" => "Roma", "kind" => "literary", "tier" => "all", "sort" => "right1",
               "limit" => 25, "offset" => 25 }
      assert_equal 200, server.call(post("/api/concord", args)).status
      assert_equal 200, server.call(post("/api/concord", { "lemma" => "λόγος" })).status
      assert_equal 200, server.call(post("/api/concord", { "query" => "pietas", "by_century" => true })).status
      %w[include_restricted sample seed format license axis].each do |switch|
        response = server.call(post("/api/concord", { "query" => "arma", switch => "x" }))
        assert_equal 400, response.status, switch
        assert_match(/#{switch}/, json_body(response).fetch("error"))
      end
      assert_equal [["nabu_concord", args], ["nabu_concord", { "lemma" => "λόγος" }],
                    ["nabu_concord", { "query" => "pietas", "by_century" => true }]], tools.calls
    end

    # The descent screen passes a word, its language, how many entries, the
    # node to open and the entry to draw from — nothing else.
    def test_etym_takes_the_readers_arguments_and_refuses_the_rest
      tools = RecordingTools.new
      server = app(tools: tools)
      args = { "lemma" => "pater", "lang" => "lat", "limit" => 10, "expand" => "lat|pater",
               "entry" => "urn:nabu:dict:x:1" }
      assert_equal 200, server.call(post("/api/etym", args)).status
      %w[include_restricted format].each do |switch|
        response = server.call(post("/api/etym", { "lemma" => "pater", switch => true }))
        assert_equal 400, response.status, switch
        assert_match(/#{switch}/, json_body(response).fetch("error"))
      end
      assert_equal 405, server.call(get("/api/etym")).status, "read with POST only"
      assert_equal [["nabu_etym", args]], tools.calls
    end

    # The lemma screen passes a word, its language and how many earliest
    # passages to read — nothing else.
    def test_lemma_takes_the_readers_arguments_and_refuses_the_rest
      tools = RecordingTools.new
      server = app(tools: tools)
      args = { "lemma" => "hostis", "language" => "lat", "earliest" => 10 }
      assert_equal 200, server.call(post("/api/lemma", args)).status
      %w[include_restricted lang format].each do |switch|
        response = server.call(post("/api/lemma", { "lemma" => "hostis", switch => "x" }))
        assert_equal 400, response.status, switch
        assert_match(/#{switch}/, json_body(response).fetch("error"))
      end
      assert_equal 405, server.call(get("/api/lemma")).status, "read with POST only"
      assert_equal [["nabu_lemma", args]], tools.calls
    end

    def test_concord_endpoint_answers_the_lines_without_restricted_ones
      body = json_body(real_app.call(post("/api/concord", { "query" => "μῆνιν" })))

      assert body.fetch("ok")
      rows = body.dig("data", "rows")
      assert_equal(["urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1"], rows.map { |row| row.fetch("urn") })
      assert_equal "μῆνιν", rows.first.fetch("keyword")
      refute_includes JSON.generate(body), "μυστικον", "restricted text never reaches the page"
    end

    def test_a_tool_argument_error_is_a_note_not_a_crash
      tools = Object.new
      def tools.call(*) = raise(Nabu::MCP::Tools::InvalidArguments, "nabu_show needs a urn")

      response = app(tools: tools).call(post("/api/show", {}))
      assert_equal 200, response.status
      body = json_body(response)
      refute body.fetch("ok")
      assert_equal "nabu_show needs a urn", body.fetch("note")
    end

    # -- version and library state ---------------------------------------------

    def test_about_reports_the_version_and_the_bind
      body = json_body(app(bind: "127.0.0.1").call(get("/api/about")))
      assert_equal Nabu::VERSION, body.dig("version", "running")
      assert_equal "127.0.0.1", body.fetch("bind")
      assert_equal false, body.dig("version", "stale")
    end

    def test_about_names_the_held_out_licence_classes_from_the_tool_layer
      body = json_body(app.call(get("/api/about")))
      assert_equal Nabu::MCP::Tools::EXCLUDED_LICENSE_CLASSES, body.fetch("withheld_classes")
    end

    def test_a_newer_program_on_disk_is_said
      Dir.mktmpdir do |dir|
        path = File.join(dir, "version.rb")
        File.write(path, "module Nabu\n  VERSION = \"99.0.0\"\nend\n")
        body = json_body(app(version_file: path).call(get("/api/about")))
        assert_equal "99.0.0", body.dig("version", "on_disk")
        assert body.dig("version", "stale")
      end
    end

    def test_the_library_changing_under_the_server_is_said
      states = %w[aaaa aaaa bbbb]
      meta = ->(id) { { "nabu/library_state" => { "id" => id, "recorded" => "2026-12-22" } } }
      tools = Object.new
      tools.define_singleton_method(:call) do |*|
        { content: [{ type: "text", text: "{}" }], isError: false, _meta: meta.call(states.shift) }
      end
      server = app(tools: tools, started_state: "aaaa")

      first = json_body(server.call(post("/api/search", { "query" => "x" })))
      assert_equal({ "state" => "aaaa", "recorded" => "2026-12-22", "started" => "aaaa", "changed" => false },
                   first.fetch("library"))
      server.call(post("/api/search", { "query" => "x" }))
      third = json_body(server.call(post("/api/search", { "query" => "x" })))
      assert_equal "bbbb", third.dig("library", "state")
      assert third.dig("library", "changed"), "the page is told the library changed since the server started"
      assert json_body(server.call(get("/api/about"))).dig("library", "changed"), "about carries it too"
    end

    def test_without_a_start_state_the_first_answer_sets_it
      tools = Object.new
      tools.define_singleton_method(:call) do |*|
        { content: [{ type: "text", text: "{}" }], isError: false,
          _meta: { "nabu/library_state" => { "id" => "cccc", "recorded" => nil } } }
      end
      body = json_body(app(tools: tools).call(post("/api/search", { "query" => "x" })))
      assert_equal "cccc", body.dig("library", "started")
      refute body.dig("library", "changed")
    end

    # -- the endpoints over the real tool table ---------------------------------

    def seed
      open = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus", adapter_class: "TestAdapter",
                                        license_class: "attribution", enabled: true)
      closed = Nabu::Store::Source.create(slug: "adhoc", name: "Ad hoc", adapter_class: "TestAdapter",
                                          license_class: "restricted", enabled: true)
      iliad = make_document(open, "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", "Iliad")
      make_passage(iliad, "#{iliad.urn}:1.1", "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος", 0)
      make_passage(iliad, "#{iliad.urn}:1.2", "οὐλομένην, ἣ μυρίʼ Ἀχαιοῖς ἄλγεʼ ἔθηκε,", 1)
      secret = make_document(closed, "urn:nabu:adhoc:1", "Secret")
      make_passage(secret, "urn:nabu:adhoc:1:1", "μῆνιν μυστικον", 0)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      shelf = Nabu::Store::Dictionary.create(source_id: open.id, slug: "lsj", title: "LSJ", language: "grc")
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: shelf.id, urn: "urn:nabu:dict:lsj:n1", entry_id: "n1", key_raw: "lo/gos",
        headword: "λόγος", headword_folded: "λογος", gloss: "word", body: "λόγος, ὁ, word",
        content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    def make_document(source, urn, title)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: "grc",
                                   content_sha256: "x", revision: 1)
    end

    def make_passage(document, urn, text, sequence)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: "grc", text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
        annotations_json: "{}", content_sha_raw: "x", revision: 1
      )
    end

    def real_app
      seed
      app(tools: Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext))
    end

    def test_search_endpoint_answers_the_tool_json_without_restricted_hits
      body = json_body(real_app.call(post("/api/search", { "query" => "μῆνιν" })))

      assert body.fetch("ok")
      urns = body.dig("data", "matches").map { |hit| hit.fetch("urn") }
      assert_equal ["urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1"], urns
      refute_includes JSON.generate(body), "μυστικον", "restricted text never reaches the page"
      hit = body.dig("data", "matches", 0)
      assert_equal %w[attribution perseus-greek grc], hit.values_at("license_class", "source", "language")
    end

    def test_show_endpoint_answers_the_passage_with_its_licence_class
      urn = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1"
      body = json_body(real_app.call(post("/api/show", { "urn" => urn })))

      data = body.fetch("data")
      assert_equal "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος", data.fetch("text")
      assert_equal %w[attribution perseus-greek Iliad], data.values_at("license_class", "source", "document_title")
    end

    def test_show_endpoint_withholds_a_restricted_passage
      body = json_body(real_app.call(post("/api/show", { "urn" => "urn:nabu:adhoc:1:1" })))

      assert_nil body["data"]
      assert_match(/license class is restricted/, body.fetch("note"))
      refute_includes JSON.generate(body), "μυστικον"
    end

    def test_define_endpoint_answers_the_entries
      body = json_body(real_app.call(post("/api/define", { "lemma" => "λογος" })))

      entry = body.dig("data", "entries", 0)
      assert_equal %w[λόγος lsj word attribution], entry.values_at("headword", "dictionary", "gloss", "license_class")
    end

    def test_char_endpoint_answers_a_note_when_no_sign_data_is_held
      body = json_body(real_app.call(post("/api/char", { "query" => "𓋹" })))

      assert body.fetch("ok")
      refute_nil body["data"] || body["note"]
    end

    def test_the_endpoints_never_write_the_library
      server = real_app
      before = %i[sources documents passages dictionary_entries].to_h { |table| [table, @catalog[table].count] }
      { "search" => { "query" => "μῆνιν" }, "show" => { "urn" => "urn:nabu:adhoc:1:1" },
        "define" => { "lemma" => "λογος" }, "char" => { "query" => "AN" } }.each do |endpoint, args|
        assert_equal 200, server.call(post("/api/#{endpoint}", args)).status, endpoint
      end
      after = %i[sources documents passages dictionary_entries].to_h { |table| [table, @catalog[table].count] }
      assert_equal before, after
    end

    # -- the wire ----------------------------------------------------------------

    # One request through the real HttpServer, so the handler is proved to
    # plug into the assistants' standard-library server unchanged.
    class Connection
      attr_reader :written

      def initialize(input)
        @input = StringIO.new(input.b)
        @written = +"".b
        @closed = false
      end

      def gets(*) = @input.gets(*)
      def read(*) = @input.read(*)
      def write(*chunks) = chunks.each { |chunk| @written << chunk.to_s.b }.sum(&:bytesize)
      def close = (@closed = true)
      def closed? = @closed
      def flush = self
    end

    def test_the_handler_runs_under_the_standard_library_server
      connection = Connection.new("GET / HTTP/1.1\r\nHost: 127.0.0.1:8790\r\n\r\n")
      Nabu::MCP::HttpServer.new(transport: app).serve(connection)

      assert_match %r{\AHTTP/1\.1 200 OK\r\n}, connection.written
      assert_includes connection.written.force_encoding(Encoding::UTF_8), "<title>Nabu Server</title>"
    end

    # The index tier rides the search and concordance routes; a count asks
    # no total beside it (the tool refuses the pair).
    def test_the_tier_and_a_count_pass_to_the_tools
      tools = RecordingTools.new
      app(tools: tools).call(post("/api/search", { "query" => "nasty brutish", "count" => true, "tier" => "print" }))
      app(tools: tools).call(post("/api/concord", { "query" => "Rodrigue", "tier" => "print" }))
      app(tools: tools).call(post("/api/search", { "query" => "arma" }))
      assert_equal [["nabu_search", { "query" => "nasty brutish", "count" => true, "tier" => "print" }],
                    ["nabu_concord", { "query" => "Rodrigue", "tier" => "print" }],
                    ["nabu_search", { "total" => true, "query" => "arma" }]], tools.calls
    end

    # -- the Vocabulary and Saved sets routes -------------------------------------

    # A desk that records every call and answers a canned record.
    class RecordingDesk
      attr_reader :calls

      def call(name, arguments)
        @calls ||= []
        @calls << [name, arguments]
        { content: [{ type: "text", text: JSON.generate({ "ok" => name }) }], isError: false }
      end
    end

    def test_the_sense_route_asks_the_search_tools_sense_desk
      tools = RecordingTools.new
      app(tools: tools).call(post("/api/sense", { "sense" => "finger", "sense_gloss" => true, "limit" => 20 }))
      assert_equal [["nabu_search", { "sense" => "finger", "sense_gloss" => true, "limit" => 20 }]], tools.calls
      refused = app(tools: tools).call(post("/api/sense", { "sense" => "finger", "include_restricted" => true }))
      assert_equal 400, refused.status
    end

    def test_the_desk_routes_pass_their_own_arguments_only
      desk = RecordingDesk.new
      server = app(desk: desk)
      answer = json_body(server.call(post("/api/vocab", { "urn" => "urn:d:1", "limit" => 5 })))
      assert answer["ok"]
      assert_equal({ "ok" => "vocab" }, answer["data"])
      server.call(post("/api/set_save", { "name" => "a", "screen" => "search", "args" => { "query" => "x" } }))
      assert_equal [["vocab", { "urn" => "urn:d:1", "limit" => 5 }],
                    ["set_save", { "name" => "a", "screen" => "search", "args" => { "query" => "x" } }]], desk.calls
      refused = server.call(post("/api/notes", { "topic" => "x", "path" => "/etc" }))
      assert_equal 400, refused.status
      assert_equal 405, server.call(get("/api/sets")).status
    end

    def test_a_server_open_to_the_network_neither_saves_nor_reruns
      desk = RecordingDesk.new
      server = app(desk: desk, bind: "0.0.0.0", allowed_hosts: nil)
      assert_equal 403, server.call(post("/api/set_save", { "name" => "a", "screen" => "search", "args" => {} })).status
      assert_equal 403, server.call(post("/api/set_rerun", { "name" => "a" })).status
      assert_equal 200, server.call(post("/api/sets", {})).status
      assert_equal [["sets", {}]], desk.calls
    end

    def test_without_a_desk_its_routes_are_not_found
      assert_equal 404, app.call(post("/api/vocab", { "urn" => "x" })).status
    end

    def test_a_desk_refusal_is_a_note_to_the_page
      desk = Nabu::UI::Desk.new(catalog: @catalog, fulltext: @fulltext, sets_dir: Dir.mktmpdir("nabu-app-sets"),
                                runner: ->(_argv) { raise "nothing runs" })
      body = json_body(app(desk: desk).call(post("/api/set_save", { "name" => "../x", "screen" => "search",
                                                                    "args" => {} })))
      refute body["ok"]
      assert_match(/name/, body["note"])
    end
  end
end
