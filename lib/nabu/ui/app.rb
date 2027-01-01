# frozen_string_literal: true

require "json"
require "uri"

require_relative "../errors"
require_relative "../version"
require_relative "../mcp/http_transport"
require_relative "../mcp/tools"
require_relative "launch"
require_relative "desk"

module Nabu
  module UI
    # The request handler behind `nabu server` (architecture §9a): the
    # reader's pages, served from the reader's own machine, and five JSON
    # endpoints that call the assistants' tool table in the same process.
    # It answers any object HttpServer hands it (#call(request) →
    # Response), so the standard-library server the MCP transport runs on
    # serves it unchanged.
    #
    # == What it serves
    #
    # - GET / (and /index.html), /app.css, /app.js — the files of PUBLIC_DIR
    #   by exact name; any other path is 404, and no path is ever joined onto
    #   the folder, so nothing outside it can be named.
    # - POST /api/search, /api/show, /api/define, /api/char, /api/concord,
    #   /api/etym, /api/lemma, /api/align, /api/cognates, /api/parallels,
    #   /api/links, /api/list, /api/works, /api/place, /api/entity,
    #   /api/language, /api/status, /api/route, /api/collocates,
    #   /api/keywords, /api/freq, /api/century, /api/signs, /api/sense,
    #   /api/person, /api/kind, /api/dated — a
    #   JSON object
    #   of arguments → the tool's answer, wrapped (#envelope). Only the
    #   arguments in ENDPOINTS pass; anything else is a 400 naming it, so
    #   `include_restricted` can never travel from a browser.
    # - POST /api/vocab, /api/formulas, /api/notes, /api/sets,
    #   /api/set_save, /api/set_rerun — the answers no tool gives, from
    #   +desk+ (UI::Desk), under the same allowlist (Desk::ENDPOINTS); 404
    #   when the server was started without one.
    # - GET /api/about — the running version, the version on disk, the
    #   bind, the library state the server started on, and the held-out
    #   licence classes (MCP::Tools::EXCLUDED_LICENSE_CLASSES).
    #
    # == What it refuses
    #
    # - A Host outside +allowed_hosts+ (loopback names on a loopback bind):
    #   403 — the DNS-rebinding guard.
    # - An Origin other than the server's own (loopback name AND its port):
    #   403, on every bind.
    # - Every verb but GET and POST: 405. The library is never written: the
    #   tool table opens every store read-only at the engine. The one write
    #   a page can ask for is a saved result set (/api/set_save), and the
    #   command line's own `--save` makes it, through its gateway
    #   (SavedSetShelf, under local/).
    #
    # Every answer carries a Content-Security-Policy of 'self' only, so a
    # page can fetch nothing from the network.
    #
    # Thread safety: HttpServer answers each connection on its own thread.
    # A tool table keeps per-call working state in itself (the search
    # tool's counter and total note, lazily filled memos), so one table
    # serves one call at a time, behind its own mutex. The read handles
    # under it are safe to share (Sequel's connection pool gives each
    # thread its own SQLite connection; the openers lock), but the table
    # is not. So the parallels call — the one that can run for seconds —
    # gets a table of its own (+slow_tools+, built with its own read
    # handles): every other screen answers while it runs. Without one,
    # every call takes its turn on the one table.
    class App
      Response = MCP::HttpTransport::Response

      PUBLIC_DIR = File.expand_path("public", __dir__)
      ASSETS = {
        "/" => ["index.html", "text/html; charset=utf-8"],
        "/index.html" => ["index.html", "text/html; charset=utf-8"],
        "/app.css" => ["app.css", "text/css; charset=utf-8"],
        "/app.js" => ["app.js", "text/javascript; charset=utf-8"]
      }.freeze

      # const: the reading slice's endpoints and the arguments each passes
      # to its tool — the reader's filters, never include_restricted. The
      # works route lists an author's works on the People card, the status
      # route a source's status line on its Holdings card; outside checks
      # reach both tools over HTTP too. The concordance route also carries the Search
      # screen's count by century (by_century: the command line's
      # `vocab --by-century`); the dated route the Vocabulary screen's By
      # century tab, the vocabulary tool's own table by century. The
      # person route draws the person records on the People screen, the
      # kind route the Kinds of text screen (Holdings). The search and
      # concordance routes carry the screens' Text choice (quality: the
      # sources' text-quality labels, comma-joined).
      ENDPOINTS = {
        "search" => ["nabu_search",
                     %w[query lemma tokens lang source tier quality from to century place kind limit offset total count
                        exact word gold_only loans within fold sign charset signset max_foreign min_chars
                        radical strokes char_component gloss_lines]],
        "show" => ["nabu_show", %w[urn parallel parallel_lang max_passages context roots]],
        "define" => ["nabu_define", %w[lemma lang limit]],
        "char" => ["nabu_char", %w[query as limit offset tone descent]],
        "concord" => ["nabu_concord",
                      %w[query lemma lang source tier quality from to century place kind sort limit offset by_century
                         loans fold sense width]],
        "etym" => ["nabu_etym", %w[lemma lang limit expand entry]],
        "lemma" => ["nabu_lemma", %w[lemma language earliest]],
        "align" => ["nabu_align", %w[ref work long renderings base witnesses]],
        "cognates" => ["nabu_cognates", %w[target work langs all limit]],
        "parallels" => ["nabu_parallels", %w[urn lang limit]],
        "links" => ["nabu_links", %w[urn limit]],
        "list" => ["nabu_list", %w[source browse lang prefix author license from to century withdrawn loans tier
                                   limit offset]],
        "works" => ["nabu_list", %w[author source lang prefix limit offset]],
        "place" => ["nabu_place", %w[query]],
        "entity" => ["nabu_entity", %w[name also source limit]],
        "language" => ["nabu_language", %w[code list curve mixing]],
        "status" => ["nabu_status", %w[source tier]],
        "person" => ["nabu_person", %w[name limit]],
        "kind" => ["nabu_kind", %w[class unmapped uncovered limit]],
        "route" => ["nabu_clarify", %w[query]],
        "collocates" => ["nabu_collocates", %w[lemma lang with lemma_tier tier window left right words measure source
                                               from to century exact seed min limit]],
        "keywords" => ["nabu_keywords", %w[lang century source against against_lang against_source lemma_tier min
                                           min_ratio all_words of against_of measure limit]],
        "freq" => ["nabu_freq", %w[urn lang source lemma from to century lemma_tier tier seed limit]],
        "century" => ["nabu_concord", %w[query lang tier from to century place]],
        "dated" => ["nabu_vocab", %w[query lang license from to century place tier]],
        "signs" => ["nabu_signs", %w[urn text lang dialect max_lines]],
        "sense" => ["nabu_search", %w[sense sense_gloss source limit]]
      }.freeze

      # const: the tools that run on the slow table when one is given —
      # the parallels lookup, seconds on a long passage.
      SLOW_TOOLS = %w[nabu_parallels].freeze

      # const: what a route asks of its tool unless the request says
      # otherwise — a search page carries its exact total; the works route
      # is the list tool's works browse; the century route is the
      # concordance tool's table by century (the `vocab --by-century`
      # table), with its first lines; the dated route is the vocabulary
      # tool's by_century — `vocab --by-century` itself: the dated library,
      # or a word across it, under a licence class too.
      ENDPOINT_DEFAULTS = { "search" => { "total" => true }, "works" => { "browse" => "works" },
                            "century" => { "by_century" => true }, "dated" => { "by_century" => true } }.freeze

      SECURITY_HEADERS = {
        "Content-Security-Policy" => "default-src 'self'; base-uri 'none'; form-action 'self'; " \
                                     "frame-ancestors 'none'",
        "X-Content-Type-Options" => "nosniff",
        "Referrer-Policy" => "no-referrer",
        "Cache-Control" => "no-store"
      }.freeze

      VERSION_FILE = File.expand_path("../version.rb", __dir__)

      # +tools+: anything answering #call(name, arguments) like MCP::Tools.
      # +allowed_hosts+: Host names admitted (nil = no Host check, an open
      # bind). +port+: the bound port (the Origin check's own origin).
      # +started_state+: the library state id when the server started (nil =
      # the first answer's state sets it). +slow_tools+: a second tool
      # table for SLOW_TOOLS (nil = they share +tools+). +desk+: the
      # UI::Desk behind the Vocabulary and Saved sets screens (nil = none).
      def initialize(tools:, port:, allowed_hosts: MCP::HttpTransport::LOOPBACK_HOSTS, bind: Launch::DEFAULT_HOST,
                     started_state: nil, version_file: VERSION_FILE, slow_tools: nil, desk: nil)
        @tools = tools
        @desk = desk
        @tools_lock = Mutex.new
        @slow_tools = slow_tools
        @slow_lock = Mutex.new
        @port = port
        @allowed_hosts = allowed_hosts&.map(&:downcase)
        @bind = bind
        @started_state = started_state
        @last_state = nil
        @version_file = version_file
        @lock = Mutex.new
      end

      # const: the warm-up's calls — what the first screens ask, on a word
      # rare enough to answer at once (zero hits is a warm answer too).
      WARM_UP_CALLS = [
        ["nabu_search", { "query" => "nabu", "limit" => 1 }],
        ["nabu_concord", { "query" => "nabu", "limit" => 1 }],
        ["nabu_show", { "urn" => "urn:nabu:warm-up" }]
      ].freeze

      # The server's start, before the first reader: each table opens its
      # read handles and fills its memos, so the first screen does not pay
      # for it (on the whole library the warm-up takes 1–2 s in the
      # background; a first concordance answer fell from 0.33 s to 0.17 s).
      # Behind each table's own lock, so a reader who arrives meanwhile
      # simply waits for it. A failure is one line on +log+, never a stop.
      def warm_up!(log: $stderr)
        @tools_lock.synchronize { WARM_UP_CALLS.each { |name, arguments| @tools.call(name, arguments) } }
        @slow_lock.synchronize { @slow_tools&.call("nabu_parallels", { "urn" => "urn:nabu:warm-up" }) }
      rescue Nabu::Error, Sequel::Error, SystemCallError => e
        log.puts("warm-up skipped: #{e.message}")
      end

      def call(request)
        return text(403, "forbidden: Host #{request.headers['host'].inspect} is not allowed") unless host_ok?(request)
        return text(403, "forbidden: Origin #{request.headers['origin']} is not this server") unless origin_ok?(request)

        if request.path.start_with?("/api/")
          api(request)
        elsif ASSETS.key?(request.path)
          request.verb == "GET" ? asset(request.path) : text(405, "method not allowed", "Allow" => "GET")
        else
          text(404, "not found")
        end
      end

      private

      # -- the pages ---------------------------------------------------------------

      def asset(path)
        name, type = ASSETS.fetch(path)
        respond(200, type, File.read(File.join(PUBLIC_DIR, name), encoding: Encoding::UTF_8))
      end

      # -- the endpoints -------------------------------------------------------------

      def api(request)
        name = request.path.delete_prefix("/api/")
        return about(request) if name == "about"
        return desk_api(request, name) if @desk && Desk::ENDPOINTS.key?(name)
        return text(404, "not found") unless ENDPOINTS.key?(name)
        return text(405, "method not allowed: POST a JSON object", "Allow" => "POST") unless request.verb == "POST"
        return error(415, "Content-Type must be application/json") unless json_content?(request)

        arguments = parse_object(request.body) or return error(400, "the body must be a JSON object")
        tool, allowed = ENDPOINTS.fetch(name)
        stranger = arguments.keys - allowed
        return error(400, "#{name} does not take #{stranger.sort.join(', ')} here") unless stranger.empty?

        defaults = ENDPOINT_DEFAULTS.fetch(name, {})
        # A count is its own total: the page's default total does not ride beside it;
        # a token query's page answers "count" for its total instead; the exact
        # and whole-word filters refuse a total, so none is asked beside them.
        totalless = arguments["count"] == true || arguments.key?("tokens") ||
                    arguments["exact"] == true || arguments["word"] == true
        defaults = defaults.except("total") if totalless
        arguments = defaults.merge(arguments)
        json(200, envelope(run_tool(tool, arguments)))
      rescue MCP::Tools::InvalidArguments => e
        json(200, { ok: false, data: nil, note: e.message, error: e.message, library: library, version: version })
      end

      # A desk route: the same checks as a tool's, the desk's own allowlist.
      # Saving and rerunning a set start the command line, so they answer
      # only a server bound to this computer.
      def desk_api(request, name)
        return text(405, "method not allowed: POST a JSON object", "Allow" => "POST") unless request.verb == "POST"
        return error(415, "Content-Type must be application/json") unless json_content?(request)
        if Desk::RUNS.include?(name) && !Launch.loopback?(@bind)
          return error(403, "saved sets are saved and run again only on a server bound to this computer")
        end

        arguments = parse_object(request.body) or return error(400, "the body must be a JSON object")
        stranger = arguments.keys - Desk::ENDPOINTS.fetch(name)
        return error(400, "#{name} does not take #{stranger.sort.join(', ')} here") unless stranger.empty?

        json(200, envelope(@desk.call(name, arguments)))
      rescue MCP::Tools::InvalidArguments => e
        json(200, { ok: false, data: nil, note: e.message, error: e.message, library: library, version: version })
      end

      # One call on its table, behind that table's lock (class note).
      def run_tool(tool, arguments)
        if @slow_tools && SLOW_TOOLS.include?(tool)
          @slow_lock.synchronize { @slow_tools.call(tool, arguments) }
        else
          @tools_lock.synchronize { @tools.call(tool, arguments) }
        end
      end

      def about(request)
        return text(405, "method not allowed", "Allow" => "GET") unless request.verb == "GET"

        # withheld_classes: the tool layer's held-out licence classes, so a
        # page lists such a holding as text, never as a link it cannot open.
        json(200, { version: version, library: library, bind: @bind,
                    withheld_classes: MCP::Tools::EXCLUDED_LICENSE_CLASSES })
      end

      # The tool's answer for a page: +data+ is the parsed JSON when the
      # tool answered JSON, +note+ the text when it answered a corpus state
      # in words (no corpus, withheld, not found); +ok+ false on a tool
      # error.
      def envelope(result)
        text = Array(result[:content]).map { |part| part[:text] || part["text"] }.join
        data = parse_json(text)
        note_state(result)
        answer = { ok: result[:isError] != true, data: data, note: data.nil? ? text : nil,
                   library: library, version: version }
        answer[:error] = text if result[:isError] == true
        answer
      end

      def note_state(result)
        state = (result[:_meta] || {})["nabu/library_state"]
        return unless state

        @lock.synchronize do
          @last_state = state
          @started_state ||= state["id"]
        end
      end

      def library
        current = @last_state || {}
        { state: current["id"], recorded: current["recorded"], started: @started_state,
          changed: !@started_state.nil? && !current["id"].nil? && current["id"] != @started_state }
      end

      # The running version, and the version of the program now on disk —
      # a long-running server keeps the code it started with.
      def version
        on_disk = File.read(@version_file)[/VERSION\s*=\s*"([^"]+)"/, 1]
        { running: Nabu::VERSION, on_disk: on_disk, stale: !on_disk.nil? && on_disk != Nabu::VERSION }
      rescue SystemCallError
        { running: Nabu::VERSION, on_disk: nil, stale: false }
      end

      # -- the guards --------------------------------------------------------------

      def host_ok?(request)
        return true if @allowed_hosts.nil?

        host = request.headers["host"].to_s.strip.downcase
        name = host.start_with?("[") ? host[/\A\[[^\]]*\]/].to_s : host.split(":", 2).first.to_s
        @allowed_hosts.include?(name)
      end

      # Absent passes (a page's own GET, curl); present must be a loopback
      # name on this server's port.
      def origin_ok?(request)
        origin = request.headers["origin"].to_s.strip
        return true if origin.empty?

        uri = URI.parse(origin)
        MCP::HttpTransport::LOOPBACK_HOSTS.include?(uri.host.to_s.downcase) && uri.port == @port
      rescue URI::InvalidURIError
        false
      end

      def json_content?(request)
        request.headers["content-type"].to_s.split(";").first.to_s.strip.casecmp?("application/json")
      end

      def parse_object(body)
        value = parse_json(body)
        value.is_a?(Hash) ? value : nil
      end

      def parse_json(text)
        JSON.parse(text.to_s)
      rescue JSON::ParserError
        nil
      end

      # -- responses ---------------------------------------------------------------

      def json(status, payload)
        respond(status, "application/json; charset=utf-8", JSON.generate(payload))
      end

      def error(status, message)
        json(status, { ok: false, error: message })
      end

      def text(status, message, extra = {})
        respond(status, "text/plain; charset=utf-8", "#{message}\n", extra)
      end

      def respond(status, type, body, extra = {})
        Response.new(status: status, headers: SECURITY_HEADERS.merge("Content-Type" => type).merge(extra), body: body)
      end
    end
  end
end
