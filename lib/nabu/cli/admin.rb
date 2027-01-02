# frozen_string_literal: true

# Nabu::CLI — operations commands: migrate-local, rebuild, verify, health,
# backup, mcp. Carved out of lib/nabu/cli.rb, the registry that loads it.
require "English"
require_relative "../ops/rebuild_preflight"
require_relative "../ops/reader_stop"
require_relative "../ops/rebuild_census"
require_relative "../ops/fulltext_narration"
require_relative "../ops/trickle"
require_relative "../ops/run_log"
require_relative "../ops/run_approvals"
require_relative "../ops/run_cards"
require_relative "../ops/silver_lemma_stages"
require_relative "../ops/rebuild_tail"

module Nabu
  class CLI < Thor
    class << self
      # Extra Ops::RebuildPreflight collaborators (its +ps_output:+ /
      # +holders:+ seams) merged into the full rebuild's preflight. Empty in
      # production — the preflight's own real probes run. The suite sets a
      # fixed process table here (test/support), so a real sync on the box
      # cannot block the CLI rebuild tests.
      attr_writer :rebuild_preflight_seams

      def rebuild_preflight_seams = @rebuild_preflight_seams || {}

      # Ops::ReaderStop collaborators (+kill:+ / +alive:+ / +sleeper:+ /
      # +wait:+) for the rebuild's stop of the library's own readers, and
      # the one-key question (+ask:+, a callable taking the question).
      # Empty in production; the suite fakes the signal and the probe.
      attr_writer :reader_stop_seams

      def reader_stop_seams = @reader_stop_seams || {}

      # Ops::RebuildTail collaborators for the rebuild's own verification
      # and backup stages: { verify: {RebuildVerify keywords}, backup:
      # {Backup keywords} }. Empty in production; the suite fixes the
      # deleted-file probe.
      attr_writer :rebuild_tail_seams

      def rebuild_tail_seams = @rebuild_tail_seams || {}
    end

    # The full rebuild's quiet tick (IndexWatcher +quiet_every+): a named
    # line a minute while one long statement holds the writer silent.
    REBUILD_QUIET_TICK = 60

    # The first line of a resumed run's log.
    RESUME_HEAD = "rebuild --resume — the latest full rebuild's remaining stages; nothing is dropped"

    # A one-time instance migration: hidden from `nabu help` (every box has
    # run it), still callable — the legacy-config refusals name it as the fix.
    desc "migrate-local", "Move the instance files (rulings, grants, profile, ledger, vectors…) into local/",
         hide: true
    def migrate_local
      config = Nabu::Config.load
      result = Nabu::LocalMigration.run(config: config)
      result.moved.each do |name|
        from, to = if [Nabu::Config::HISTORY_DB_FILENAME, Nabu::VectorsHome::FILENAME].include?(name)
                     ["db/", "local/"]
                   elsif Nabu::LocalMigration::SHELF_SLUGS.include?(name)
                     ["canonical/", "local/shelves/"]
                   else
                     ["config/", "local/config/"]
                   end
        say "moved   #{from}#{name} -> #{to}#{name}"
      end
      result.conflicts.each do |name|
        say "CONFLICT: #{name} exists at BOTH its legacy home and local/ — the local copy governs; " \
            "reconcile and delete the straggler by hand", :yellow
      end
      result.waiting.each { |line| say line, :yellow }
      nothing = result.moved.empty? && result.conflicts.empty? && result.waiting.empty?
      say "nothing to move — the local/ layout is current" if nothing
    end

    desc "rebuild", "Rebuild the derived db/ from canonical/ (parse-only; no fetch)"
    option :dry_run, type: :boolean, default: false,
                     desc: "Print what would happen and change nothing"
    option :profile, type: :boolean, default: false,
                     desc: "Print the per-source/per-stage timing table after the rebuild (P36-0)"
    option :incremental, type: :boolean, default: false,
                         desc: "Keep the catalog; re-derive only fingerprint-dirty sources " \
                               "(full rebuild remains the reference)"
    option :trust_stages, type: :boolean, default: false,
                          desc: "--incremental only (P87-3): mint the fulltext stage stamps at " \
                                "current versions without re-deriving — ONLY when this index " \
                                "was built by the current code"
    option :trust_derivations, type: :boolean, default: false,
                               desc: "--incremental only (P89-1): re-stamp parser-drift-only sources " \
                                     "without replay when git vouches their own parser files predate " \
                                     "the stamp — the bridge for a catalog built by current code"
    option :full_links, type: :boolean, default: false,
                        desc: "Carry no links scope this run: re-mine every recorded scope and " \
                              "compare the would-be-carried ones against their stamps (the " \
                              "self-check, forced now; it also runs every " \
                              "#{Nabu::LinkStamps::SELF_CHECK_EVERY}th links stage)"
    option :parse_workers, type: :numeric,
                           desc: "Forked parse workers for parallel-replay sources (1 = serial; " \
                                 "default: rebuild.parse_workers setting, else cores - 1, capped)"
    option :verbose, type: :boolean, default: false, desc: Nabu::Ops::StageGuide::OPTION_DESC
    option :deadline, type: :numeric, banner: "MINUTES",
                      desc: "Arm the index watcher's kill at MINUTES (default: heartbeats only — " \
                            "a rebuild is never killed on a backward-looking estimate)"
    option :keep_readers, type: :boolean, default: false,
                          desc: "Do not stop the library's own reader servers (nabu server, nabu mcp) when they pin " \
                                "the files the rebuild drops and the disk is short for that alone — refuse " \
                                "instead. By default the rebuild stops them, and starts the servers again at its end"
    option :stop_readers, type: :boolean, default: false, hide: true,
                          desc: "Kept for old scripts: stopping the pinning readers is the default now"
    option :resume, type: :boolean, default: false,
                    desc: "Continue the latest full rebuild that stopped after its loads: nothing is dropped, " \
                          "the stages it finished are skipped, the rest run under the same run row"
    def rebuild
      config = Nabu::Config.load
      parse_workers = rebuild_parse_workers(config)
      registry = Nabu::SourceRegistry.load(config.sources_path)
      # db/ is derived data by design (architecture §1); dropping it is the whole
      # point, so a real run needs no confirmation. An empty registry has nothing
      # to replay.
      return say("Nothing to rebuild: no sources registered.") if registry.empty?

      if options[:incremental]
        # P62 rider: a live writer corrupts nothing (derived data) but wastes
        # both runs; the pre-flight fails in a quarter second instead.
        Nabu::Store.assert_writable!(config.catalog_path) unless options[:dry_run]
        return rebuild_incremental(config, registry, parse_workers)
      end

      rebuilder = Nabu::Ops::RebuildEntry.rebuilder(config: config, registry: registry,
                                                    full_links: options[:full_links], parse_workers: parse_workers)
      return resume_full_rebuild(config, registry, rebuilder) if options[:resume]

      plan = rebuilder.plan
      # The local-lemmas shelf's lanes: each projected as a stage at the
      # run's end (rebuild_silver_lemmas), priced in the preflight.
      silver = Nabu::Ops::SilverLemmaStages.languages(config)
      # The full rebuild's preflight (Ops::RebuildPreflight): the priced
      # stage plan, the drop-first disk arithmetic and the writers — read
      # and announced BEFORE anything is dropped; a blocker refuses here.
      preflight = rebuild_preflight(config, plan, silver: silver)
      if options[:dry_run]
        # --profile implies nothing extra on a dry run: there is no run to time.
        print_plan(plan)
        Nabu::Ops::RebuildPreflight.render(preflight).each { |line| say line }
        say silver_plan_line(config, silver)
      else
        preflight = stop_pinning_readers(preflight) { rebuild_preflight(config, plan, silver: silver) }
        run_full_rebuild(config, registry, rebuilder, preflight, silver)
      end
    rescue Nabu::CatalogBusyError => e
      raise Thor::Error, e.message
    rescue Sequel::DatabaseError => e
      raise unless Nabu::Store.busy_error?(e)

      raise Thor::Error, "#{Nabu::CatalogBusyError.new(config.catalog_path).message} " \
                         "(a writer arrived mid-rebuild; rebuilds are simply re-run)"
    end

    desc "verify", "Re-hash canonical files against the catalog (bitrot/tamper check; cronnable)"
    def verify
      config = Nabu::Config.load
      registry = Nabu::SourceRegistry.load(config.sources_path)
      catalog = open_catalog(config)
      raise Thor::Error, "no catalog — run nabu sync or nabu rebuild" unless catalog

      result = Nabu::Verify.new(config: config, registry: registry, db: catalog).run
      print_verify(result)
      # A clean run returns normally (exit 0); any mismatch/missing/unparseable
      # exits 1 via the shared Thor::Error path, the report already on stdout.
      raise Thor::Error, verify_failure_summary(result) unless result.clean?
    ensure
      catalog&.disconnect
    end

    desc "health", "Source health checks (run-history trends + live golden replay; --remote for the upstream probe)"
    option :remote, type: :boolean, default: false,
                    desc: "Probe every registered upstream (git ls-remote + license drift); no cloning, no corpus fetch"
    option :backfill_pins, type: :boolean, default: false,
                           desc: "Record ledger pins for pre-ledger sources from local clones / state files; no network"
    option :all, type: :boolean, default: false,
                 desc: "The full board: check every source (modules + unfocused included) AND show every " \
                       "row (the default view prints findings only; ok/by-design rows fold into a rollup)"
    option :accept_creep, type: :string, banner: "SLUG",
                          desc: "Record owner acceptance of SLUG's current quarantine baseline " \
                                "(quiets the creep alarm; it re-arms past the accepted level)"
    option :accept_shed, type: :string, banner: "SLUG",
                         desc: "Record owner acceptance of SLUG's current withdrawal shed " \
                               "(quiets the creep alarm; it re-arms past the accepted level)"
    option :note, type: :string,
                  desc: "Optional rationale recorded with --accept-creep / --accept-shed"
    def health
      # Bare `health` is the local, no-network P5-5 check (run-history trends +
      # live golden replay). --remote is the P5-3 upstream probe.
      # --backfill-pins (P15-7) is the one-shot pin recovery. --accept-creep
      # (P43-0) books a reviewed creep anomaly durably in the ledger. Each
      # keeps its own helper, db lifetime, and exit-code raise.
      return run_backfill_pins if options[:backfill_pins]
      return run_accept_creep(options[:accept_creep]) if options[:accept_creep]
      return run_accept_shed(options[:accept_shed]) if options[:accept_shed]

      options[:remote] ? run_remote_health : run_local_health
    end

    desc "mcp", "Serve the corpus to an AI client over MCP (stdio, read-only) — see docs/mcp.md"
    long_desc <<~HELP, wrap: false
      Run the Model Context Protocol server on stdin/stdout: a READ-ONLY
      conversational surface over the local nabu corpus, exposing twenty-four
      tools — nabu_search (full-text, lemma, morph, similar), nabu_show,
      nabu_concord (KWIC), nabu_align, nabu_parallels, nabu_links,
      nabu_define (the dictionary shelves), nabu_etym, nabu_cognates,
      nabu_char, nabu_signs, nabu_place, nabu_clarify (the reference
      normalizer), nabu_entity (passages naming a person), nabu_lemma (the
      lemma card, rates per million words), nabu_collocates (a lemma's
      collocates by logDice), nabu_freq (the commonest words or lemmas of a language, source
      or document), nabu_keywords (keywords of one subcorpus
      against another), nabu_list (a source's documents, authors, works, the
      sources), nabu_language (the language desk), nabu_vocab (a text's
      vocabulary, the dated library by century), nabu_person (the person
      desk), nabu_kind (the kinds of document held),
      and nabu_status (coverage) — to
      any MCP client (Claude Code, Claude Desktop). The catalog and index are opened
      SQLITE_OPEN_READONLY: this process is POSITIVELY unable to write to db/.

      This is a plumbing command, not an interactive one. STDOUT IS THE PROTOCOL
      CHANNEL — it carries newline-delimited JSON-RPC and nothing else.
      Diagnostics go to stderr, or appended to a file with --log FILE. The
      openers are lazy and read-only, so a corpus that appears or is rebuilt
      mid-session is picked up without a restart. The server runs until stdin
      closes (EOF) or it is signalled (SIGINT/SIGTERM), then exits 0.

      You normally never type this yourself — a client spawns it. This repo ships
      .mcp.json, so opening Claude Code in the repo registers nabu automatically.
      User-scope, Claude Desktop, the tool reference, the license/attribution
      stance, and an example transcript are in docs/mcp.md.

      --http serves the SAME tools over the MCP streamable-HTTP transport
      instead (POST JSON-RPC to /mcp; JSON responses, sessions via the
      Mcp-Session-Id header; no server-initiated SSE stream — see
      Nabu::MCP::HttpTransport for the exact subset). PORT sets the port
      (default 8080), NABU_MCP_HOST the bind address (default 127.0.0.1;
      a container sets 0.0.0.0), NABU_MCP_ALLOWED_ORIGINS extra browser
      origins (loopback origins always pass). Runs until SIGINT/SIGTERM.

      Examples:
        nabu mcp                       # a client spawns this; speaks JSON-RPC on stdio
        nabu mcp --log /tmp/nabu-mcp.log   # tee diagnostics to a file (stdout stays clean)
        PORT=8081 nabu mcp --http      # streamable HTTP on http://127.0.0.1:8081/mcp
    HELP
    option :log, type: :string, banner: "FILE",
                 desc: "Append diagnostics to FILE instead of stderr (stdout is the protocol channel)"
    option :http, type: :boolean, default: false,
                  desc: "Serve the MCP streamable-HTTP transport on POST /mcp instead of stdio " \
                        "(port from PORT, default #{Nabu::MCP::HttpServer::DEFAULT_PORT}; bind address " \
                        "from NABU_MCP_HOST, default #{Nabu::MCP::HttpServer::DEFAULT_HOST})"
    def mcp
      config = Nabu::Config.load
      log = mcp_log(options[:log])
      tools = mcp_tools(config)
      install_mcp_signal_traps
      return serve_mcp_http(tools, log) if options[:http]

      $stdout.sync = true
      # stdout carries protocol only; every diagnostic goes to the log IO.
      Nabu::MCP::Server.new(tools: tools, log: log).run($stdin, $stdout)
    ensure
      log.close if log && !log.equal?($stderr)
    end

    no_commands do
      # The read-only tool layer every MCP transport serves — ONE builder, so
      # stdio and HTTP cannot drift apart (same openers, same watchdog, same
      # license etiquette).
      # +settle_vectors+ false (`nabu server`): skip the vectors-home move,
      # the one step here that may touch the disk — the pages never write.
      def mcp_tools(config, settle_vectors: true)
        registry = Nabu::SourceRegistry.load(config.sources_path)
        # Lazy, memoizing, read-only openers (Nabu::ReadonlyOpener — a
        # later sweep extracted the P8-2 plumbing): resolved on every tool call, so a
        # corpus that appears or is rebuilt mid-session is picked up without
        # a restart; nil when the file is absent (Tools renders the graceful
        # "no corpus" / "rebuilding" states). The watchdog below vacates
        # stale handles on IDLE sessions too — the P93 incident: a deleted
        # pre-rebuild catalog's 118 GB stayed pinned for days because the
        # per-call re-stat never ran without a call.
        config.vectors_path if settle_vectors # the store's first use: moves a db/ store home when nothing holds it
        openers = {
          catalog: Nabu::ReadonlyOpener.new(config.catalog_path) do
            Nabu::Store::FoldVersion.adopt!(Nabu::Store.connect(config.catalog_path, readonly: true))
          end,
          fulltext: Nabu::ReadonlyOpener.new(config.fulltext_path) do
            Nabu::Store::FoldVersion.adopt!(Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true))
          end,
          # The history ledger, read-only (P14-12): nabu_status surfaces the
          # cached upstream-drift verdicts from source_probes. MCP reads the raw
          # dataset (no model binding) and NEVER probes upstreams live.
          ledger: Nabu::ReadonlyOpener.new(config.history_path) do
            Nabu::Store.connect(config.history_path, readonly: true)
          end,
          # The links journal, read-only (P16-1): nabu_links reads batch-mined
          # edges. Absent file = no batch has run (a graceful state).
          # The mined-layers store rides the same handle (Store::LinkLayers).
          links: Nabu::ReadonlyOpener.new(config.links_path, config.mined_links_path) do
            Nabu::Store::LinkLayers.open_readonly(config)
          end,
          # The vector store, read-only (P93-5): nabu_search's similar_to.
          # Absent file = never embedded (the honest-note state). Its path
          # is resolved at every use (Nabu::VectorsHome.opener), so a store
          # moved from db/ to local/ under a running server is followed.
          vectors: Nabu::VectorsHome.opener(db_dir: config.db_dir, local_dir: config.local_dir)
        }
        Nabu::ReadonlyOpener.watch(openers.values)
        Nabu::MCP::Tools.new(
          catalog: openers[:catalog].to_proc,
          fulltext: openers[:fulltext].to_proc,
          ledger: openers[:ledger].to_proc,
          links: openers[:links].to_proc,
          vectors: openers[:vectors].to_proc,
          # Static config, loaded once — a malformed registry fails HERE, loudly,
          # not mid-conversation.
          alignments: Nabu::AlignmentRegistry.load(config.alignments_path),
          # The source registry (P23-3b): authoritative for enablement, so
          # nabu_status renders a sources.yml flip immediately (the db row only
          # mirrors it at the source's next sync).
          registry: registry,
          # The enabled-slug set (P44-r3b): nabu_status's sources array defaults
          # to this box's enabled sources, matching the CLI list/status default.
          enabled_slugs: mcp_enabled_slugs(config, registry),
          # The Pleiades gazetteer (P44-3): :auto = feature-detect lazily per
          # call (nabu_place, nabu_show findspot) — the derived catalog place
          # index when a sync/rebuild has built it (P45-6, instant), else the
          # canonical dump; an unsynced box degrades exactly like the CLI,
          # never crashes.
          pleiades: :auto,
          # The Oracc Sign List (P53-2): :auto = feature-detect canonical/osl
          # lazily per call (nabu_signs); an unsynced box notes the sync hint,
          # every other tool byte-identical (the lane-off rule).
          sign_list: :auto,
          # The sign-card seams (P68-3, nabu_char): same lazy feature-detect
          # posture — CDLI readings ride canonical/osl/00etc, the Egyptian
          # spine canonical/unikemet.
          readings: :auto, hieroglyphs: :auto, jsesh_signs: :auto,
          # The Unicode Character Database (canonical/ucd): the generic
          # card for every other encoded character, same lazy posture.
          ucd: :auto,
          # The published language-dossier overlay (nabu_language), same posture.
          language_dossiers: :auto,
          # Tibetan word segmentation (P54-2): :auto = feature-detect
          # canonical/nabu-data lazily inside Query::Show (nothing loads
          # unless nabu_show is asked for a segmented render); an unsynced
          # box answers the flag with the sync-hint note.
          tibetan_words: :auto,
          # The nabu-lects module (P57-4): :auto = feature-detect
          # canonical/nabu-lects lazily per call (nabu_search's `lect`
          # filter); an unsynced box answers `lect` with an InvalidArguments
          # naming the module, every other tool byte-identical.
          lects: :auto,
          # The lect-provenance gloss seams (P81 U-5): static config, loaded
          # once — the rules' tier: words and the override rows' tier: map,
          # joined against each shown document's facet basis.
          lect_rules: Nabu::LectRules.load(config.lect_facet_rules_paths),
          lect_override_tiers: Nabu::Lects.override_tiers(config.lect_overrides_paths),
          # The facet map (static, loaded once): the token-sense rules behind
          # nabu_search's `sense` desk and nabu_show's `senses` flag.
          facet_map: Nabu::FacetMap.load_default(config: config),
          # The reference-scan anchors (static, loaded once): nabu_define /
          # nabu_show citations of configured print works point at the scan.
          scan_anchors: Nabu::Query::ScanAnchors.load_default(config: config)
        )
      end

      # `nabu mcp --http`: the streamable-HTTP transport (HttpTransport has
      # the spec subset). One Server per session, all over the same tools.
      def serve_mcp_http(tools, log)
        host = Nabu::MCP::HttpServer.host_from(ENV)
        port = Nabu::MCP::HttpServer.port_from(ENV)
        transport = Nabu::MCP::HttpTransport.new(
          server_factory: -> { Nabu::MCP::Server.new(tools: tools, log: log) },
          allowed_origins: Nabu::MCP::HttpServer.allowed_origins_from(ENV),
          allowed_hosts: Nabu::MCP::HttpServer.allowed_hosts_for(host), log: log
        )
        listener = Nabu::MCP::HttpServer.listen(host: host, port: port)
        log.puts("nabu-mcp: streamable HTTP on http://#{host}:#{listener.local_address.ip_port}" \
                 "#{Nabu::MCP::HttpTransport::ENDPOINT}")
        Nabu::MCP::HttpServer.new(transport: transport, log: log).run(listener)
      rescue Nabu::Error, SystemCallError => e
        raise Thor::Error, "mcp --http: #{e.message}"
      ensure
        listener&.close
      end
    end

    desc "server", "Open the library in your web browser — Nabu Server (reads the library, this computer only)"
    long_desc <<~HELP, wrap: false
      Start Nabu Server: pages served from this computer and opened in your
      web browser, for reading the library without the command line —
      search, read a passage with its source, licence and date, look a word
      up in the dictionaries, open a sign card (hieroglyph or
      cuneiform), see a word in context (the concordance, its lines
      counted, ordered, paged and saved as a file), draw a word's line
      of descent from the etymological dictionaries, and see a lemma's
      attestation century by century with its earliest passages, count
      collocates, keywords and frequencies, read cuneiform transliteration
      sign by sign; a text's vocabulary, word senses, formulas and your
      notes; your saved result sets. The pages call the
      same read-only tools the assistants use (`nabu mcp`), in this process: every database is opened read-only,
      restricted-licence texts are never shown, and the pages fetch nothing
      from the network. The one write is a result set saved from a page,
      made by running the command shown with --save (local/saved-sets/),
      and only on a server bound to this computer.

      It listens on 127.0.0.1 (this computer only) on port #{Nabu::UI::Launch::DEFAULT_PORT}, or any
      free port when that one is taken, prints the address and opens it in
      the browser. Leave it running while you read; stop it with Ctrl-C. The
      pages show the program's version, and say so when the library changes
      under a server left running (a sync or rebuild) or a newer program is
      on disk.

      --bind with another address (0.0.0.0, a LAN address) lets OTHER
      machines read these pages; it is refused unless --open-to-network is
      given too, and the server then states the risk on its first line.
      NABU_MCP_HOST is not read.

      Examples:
        nabu server                    # opens http://127.0.0.1:#{Nabu::UI::Launch::DEFAULT_PORT}/
        nabu server --port 9000 --no-browser
    HELP
    option :port, type: :numeric, banner: "N",
                  desc: "Port to listen on (default #{Nabu::UI::Launch::DEFAULT_PORT}, or any free one if " \
                        "that is taken; 0 = any free port)"
    option :browser, type: :boolean, default: true,
                     desc: "Open the address in the web browser (--no-browser to only print it)"
    option :bind, type: :string, banner: "ADDRESS",
                  desc: "Listen on ADDRESS instead of #{Nabu::UI::Launch::DEFAULT_HOST} " \
                        "(a non-local address needs --open-to-network)"
    option :open_to_network, type: :boolean, default: false,
                             desc: "Allow --bind to an address other machines can reach"
    def server
      host = Nabu::UI::Launch.bind_address(bind: options[:bind], open_to_network: options[:open_to_network])
      config = Nabu::Config.load
      listener = server_listen(host, options[:port])
      port = listener.local_address.ip_port
      url = Nabu::UI::Launch.address(host, port)
      risk = Nabu::UI::Launch.risk_line(host)
      warn(risk) if risk
      # Two tool tables, each with its own read handles: the parallels
      # lookup runs on the second, so it never holds up the other screens
      # (UI::App's thread-safety note).
      app = Nabu::UI::App.new(tools: mcp_tools(config, settle_vectors: false),
                              slow_tools: mcp_tools(config, settle_vectors: false), port: port, bind: host,
                              allowed_hosts: Nabu::UI::Launch.allowed_hosts(host),
                              started_state: server_library_state(config), desk: server_desk(config))
      install_mcp_signal_traps
      # The first screen should not pay for opening the stores: warm both
      # tables while the reader's browser loads the page.
      Thread.new { app.warm_up! }
      puts "Nabu Server #{Nabu::VERSION} — #{url}"
      puts "Reads the library; writes only the result sets you save. Stop it with Ctrl-C."
      server_open_browser(url) if options[:browser]
      Nabu::MCP::HttpServer.new(transport: app, log: $stderr).run(listener)
    rescue Nabu::Error, SystemCallError => e
      raise Thor::Error, "server: #{e.message}"
    ensure
      listener&.close
    end

    no_commands do
      # The listener: an asked-for port exactly; the default port, or any
      # free one when it is taken (said in one line).
      def server_listen(host, port)
        return Nabu::MCP::HttpServer.listen(host: host, port: port) unless port.nil?

        begin
          Nabu::MCP::HttpServer.listen(host: host, port: Nabu::UI::Launch::DEFAULT_PORT)
        rescue Errno::EADDRINUSE
          puts "port #{Nabu::UI::Launch::DEFAULT_PORT} is taken — using a free one"
          Nabu::MCP::HttpServer.listen(host: host, port: 0)
        end
      end

      # The Vocabulary and Saved sets screens' answers (UI::Desk), on read
      # handles of their own; a set is saved by the command line's --save.
      def server_desk(config)
        openers = {
          catalog: Nabu::ReadonlyOpener.new(config.catalog_path) do
            Nabu::Store::FoldVersion.adopt!(Nabu::Store.connect(config.catalog_path, readonly: true))
          end,
          fulltext: Nabu::ReadonlyOpener.new(config.fulltext_path) do
            Nabu::Store::FoldVersion.adopt!(Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true))
          end
        }
        Nabu::ReadonlyOpener.watch(openers.values)
        Nabu::UI::Desk.new(catalog: openers[:catalog].to_proc, fulltext: openers[:fulltext].to_proc,
                           sets_dir: Nabu::SavedSetShelf.dir(config))
      end

      # The library state the server starts on (read-only), so the pages can
      # say when it changes; nil when there is no catalog yet.
      def server_library_state(config)
        return nil unless File.exist?(config.catalog_path)

        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        ledger = Nabu::Store.connect(config.history_path, readonly: true) if File.exist?(config.history_path)
        Nabu::Ops::LibraryState.current(catalog: catalog, ledger: ledger)&.id
      rescue Sequel::DatabaseError
        nil
      ensure
        catalog&.disconnect
        ledger&.disconnect
      end

      def server_open_browser(url)
        Nabu::Shell.run(*Nabu::UI::Launch.browser_command(url))
      rescue Nabu::Error => e
        puts "could not open a browser (#{e.message.lines.first&.strip}) — open #{url} yourself"
      end
    end

    desc "backup", "Snapshot the permanent set (canonical/, config/, local/, .docs/) — never the derived dbs"
    long_desc <<~HELP, wrap: false
      File-level rsync backup (architecture §8, P7-2; the P71 three-folder
      contract) — the concept's promise: restorable from a plain rsync copy
      with zero services running. The REQUIRED set is everything permanent:

        canonical/   the asset, INCLUDING every .attic/ (upstream-scrapped
                     files that exist nowhere else — a per-slug git mirror
                     would miss them; file-level or nothing)
        config/      the project definition (registries, rules, postures)
        local/       THE INSTANCE, whole: the history ledger, the semantic
                     vectors (local/vectors.sqlite3 — half a day of
                     embedding), the mined link layers, the owner shelves
                     (language, library, source, notes, lemmas, places),
                     the instance config (rulings, grants, approvals,
                     settings) — never in the repo. Each run lists every
                     one of these homes with its size.

      Everything under db/ is derived (`nabu rebuild` regenerates it from
      the three folders) and is NEVER backed up (owner ruling 2026-08-16):
      restore = clone the repo, rsync the folders back, `nabu rebuild`.
      A pre-P71 box whose ledger still sits at db/history.sqlite3 is
      refused up front — run `nabu migrate-local` first, then back up. A
      box still holding db/vectors.sqlite3 has it moved into local/ first
      (a rename); while a process holds that file the backup is refused.

      ONE COMMAND, every step inside it:
        1. the guards: a target, a mounted volume, not inside the library;
        2. measure: what each folder holds and what is new since the last
           generation — and a SPACE PREFLIGHT: refused when the volume
           lacks room for the new bytes;
        3. copy: a new GENERATION, TARGET/generations/<UTC stamp>/, whose
           unchanged files are hard links into the previous one (one bad
           night never overwrites the last good copy);
        4. verify: every file present when the copy began is checked in
           the copy (size and modification time);
        5. retention: after a VERIFIED run, the newest #{Nabu::Backup::KEEP} verified
           generations stay, older ones go;
        6. the run is recorded in the ledger (when, the set and its sizes,
           the target, verified or not) — refusals included.
      Steps 2–4 each show one live progress line.

      --status prints the ledger's record and the generations on the target,
      and exits 1 when a copy is overdue: the backup past
      #{Nabu::Store::BackupRuns::VOLUME_MAX_AGE_DAYS} days, or the second copy (a whole-library export for
      the other box: `nabu reconstruct backupset --whole --export DIR`) past
      #{Nabu::Store::BackupRuns::TRANSFER_MAX_AGE_DAYS} days. `nabu status`, `nabu health` and `nabu index doctor` print the
      same lines.

      Target: local/config/settings.yml `backup: target:` (a path under a
      mounted external volume), overridable with --to PATH.

      THE MOUNT-POINT GUARD: the target must live on a REAL mounted volume. If
      the volume is not mounted, the path is a bare directory on the boot disk,
      and rsync would silently back up onto it — then shadow the real volume once
      it mounts. backup REFUSES this unless --allow-unmounted (for deliberately
      local targets: the drill, a scratch copy).

      --dry-run measures and prices the run and changes nothing.

      Examples:
        nabu backup                                   # to the configured volume
        nabu backup --to /Volumes/NabuBackup/nabu     # explicit target
        nabu backup --dry-run                          # show the plan
        nabu backup --status                           # when did each copy last verify?
    HELP
    option :to, type: :string,
                desc: "Target path override (default: backup.target in the local/config/settings.yml overlay)"
    option :dry_run, type: :boolean, default: false, desc: "Measure and price the run; change nothing"
    option :allow_unmounted, type: :boolean, default: false,
                             desc: "Skip the mount-point guard (for a deliberately-local target)"
    option :status, type: :boolean, default: false,
                    desc: "Print the backup record and the generations; exit 1 when a copy is overdue"
    def backup
      config = Nabu::Config.load
      return backup_status(config) if options[:status]

      ledger = options[:dry_run] ? nil : open_or_create_ledger(config)
      progress = Nabu::ByteProgress.new(io: $stderr, width: -> { Nabu::CLI::ProgressLine.width })
      result = progress.watch do
        Nabu::Backup.new(
          config: config, target: options[:to], ledger: ledger, progress: progress,
          dry_run: options[:dry_run], allow_unmounted: options[:allow_unmounted]
        ).run
      end
      print_backup(result)
      Nabu::Store::BackupRuns.lines(ledger, transfer_target: config.transfer_target).each { |line| say line } if ledger
      raise Thor::Error, backup_failure_summary(result) unless result.ok?
    rescue Nabu::Backup::Error => e
      # No target, a guard, or no room: a clean stderr message + exit 1
      # (the ledger row says "refused" with the same reason).
      raise Thor::Error, e.message
    ensure
      ledger&.disconnect
    end

    no_commands do
      # The full rebuild's preflight report over the plan's replayable
      # sources, the ledger read through a short read-only-in-effect handle.
      def rebuild_preflight(config, plan, silver: [])
        ledger = open_ledger(config)
        slugs = plan.items.select { |_, action| action == :replay }.map(&:first)
        Nabu::Ops::RebuildPreflight.new(db_dir: config.db_dir, catalog_path: config.catalog_path,
                                        fulltext_path: config.fulltext_path, canonical_dir: config.canonical_dir,
                                        slugs: slugs, ledger: ledger,
                                        trickle_dir: File.join(config.local_dir, Nabu::Ops::Trickle::DIRNAME),
                                        live_runs: -> { run_cards(config).live },
                                        # A received copy's record, beside db/ (the
                                        # fresh-box estimate when no db exists).
                                        record_path: File.join(File.dirname(config.db_dir),
                                                               Nabu::Ops::RebuildPreflight::RECORD_FILE),
                                        silver_languages: silver, backup_target: config.backup_target,
                                        **self.class.rebuild_preflight_seams).report
      ensure
        ledger&.disconnect
      end

      # The library's own reader servers pinning the files the drop would
      # free, when their exit alone clears the run (Report#readers_to_stop):
      # stopped by default (--keep-readers refuses instead), each one's
      # command line, working directory and port read first so the run
      # can start it again at its end (#restart_readers); then the
      # preflight is read again (the block) and that reading governs. A
      # foreign holder is never stopped (the preflight offers only the
      # library's readers).
      def stop_pinning_readers(preflight)
        readers = preflight.readers_to_stop
        return preflight if readers.empty? || options[:keep_readers]

        seams = self.class.reader_stop_seams
        pids = readers.map(&:pid)
        @stopped_readers = Nabu::Ops::ReaderStop.capture(pids, **seams.slice(:args, :cwd, :port))
        result = Nabu::Ops::ReaderStop.stop!(pids, **seams.slice(:kill, :alive, :sleeper, :wait))
        result.stopped.each { |pid| say "stopped pid #{pid} — the rebuild starts it again at its end" }
        result.survivors.each { |pid| say "pid #{pid} did not exit within #{Nabu::Ops::ReaderStop::WAIT}s", :yellow }
        result.refused.each { |pid| say "pid #{pid} could not be signalled (another user's process)", :yellow }
        @stopped_readers = @stopped_readers.select { |reader| result.stopped.include?(reader.pid) }
        yield
      end

      # The run's last act, whether it completed or not: the readers it
      # stopped are started again (Ops::ReaderStop.restart! — never
      # raises), one line each, and after an unfinished run what they
      # serve.
      def restart_readers(config, log, completed)
        readers = @stopped_readers || []
        return if readers.empty?

        @stopped_readers = nil
        out = lambda do |line|
          log&.line(line)
          say line
        end
        out.call(serving_line(config)) unless completed
        target = log ? File.join(File.dirname(log.path), "readers-restarted.log") : File::NULL
        spawn = self.class.reader_stop_seams[:spawn]
        lines = if spawn
                  Nabu::Ops::ReaderStop.restart!(readers, log: target, spawn: spawn)
                else
                  Nabu::Ops::ReaderStop.restart!(readers, log: target)
                end
        lines.each { |line| out.call(line) }
      end

      # What a reader started after an unfinished run serves.
      def serving_line(config)
        ledger = Nabu::Store.connect(config.history_path, readonly: true)
        row = ledger[Nabu::Store::RebuildRuns::TABLE].where(mode: "full").order(Sequel.desc(:id)).first
        stage = row && row[:notes].to_s[/\Afailed in (\S+):/, 1]
        done = row ? Nabu::Store::RebuildRuns.done_stages(ledger, row[:id]) : []
        what = done.include?("fulltext_index") ? "the rebuilt catalogue and index" : "a partial catalogue and index"
        "the readers started again serve #{what} as the run left it#{" (it stopped in #{stage})" if stage}"
      rescue Sequel::DatabaseError
        "the readers started again serve the library as the unfinished run left it"
      ensure
        ledger&.disconnect
      end

      # The real full run: its own flushed log first (Ops::RunLog — the
      # path is the first line printed), the preflight announced (the
      # terminal gets the heaviest stages, the log every stage), a blocker
      # refusing BEFORE the drop, then the supervised run with every stage
      # and watcher line teed into the log. The run ends with its tail
      # (Ops::RebuildTail — the lemma shelf's lanes, the form tables, the
      # planner statistics after them, the verification, the backup), so
      # nothing is left to run after it. A run that does not complete says
      # so as the log's last line, with `--resume` when its loads finished.
      def run_full_rebuild(config, registry, rebuilder, preflight, silver = [])
        log = Nabu::Ops::RunLog.open(kind: "rebuild")
        outcome = nil
        say "rebuild log → #{log.path}  (follow it with: tail -f #{log.path})"
        Nabu::Ops::RebuildPreflight.render(preflight, stages: false).each { |line| say line }
        Nabu::Ops::RebuildPreflight.render(preflight).each { |line| log.line(line) }
        if preflight.blocked?
          outcome = "REFUSED before anything was dropped — #{preflight.blockers.join('; ')}"
          log.line(outcome)
          raise Thor::Error, "rebuild #{outcome}"
        end
        # P62 rider: the catalog's own write probe (a non-cooperating holder
        # the lock files cannot name) — fails in a quarter second.
        Nabu::Store.assert_writable!(config.catalog_path)
        rebuild_census(config, log)
        explain_command(:rebuild)
        card = start_rebuild_card(config, log: log, forecast: preflight.forecast)
        estimate = watcher_estimate(config, kind: "rebuild")
        result = supervised_index_write(config, label: "rebuild", estimate: estimate, arm_kill: false,
                                                log: log, quiet_every: REBUILD_QUIET_TICK) do
          reporter = beating(log.tee(progress_reporter), card)
          announcing = announce_silver_next(narrated_fulltext(reporter, config), silver)
          tail = rebuild_tail(config, registry, silver, reporter: reporter, log: log,
                                                        etas: silver_etas(preflight.forecast))
          rebuilder.run(progress: priced_loads(announcing, preflight.forecast.load_etas), tail: tail,
                        code_digest: derivation_code_digest)
        end
        finish_progress
        log.close_stage
        outcome = "rebuild COMPLETED — #{result.outcomes.size} source(s) replayed, #{result.skips.size} skipped, " \
                  "indexed #{result.indexed} passages#{tail_words(config, silver)} — nothing is left to run"
        log.line(outcome)
        print_result(result)
        print_profile(result.profile) if options[:profile]
      rescue Nabu::Error => e
        # A stage's own failure (a failed check, a backup copy): its one
        # line, never a backtrace; the log's last line says what is left.
        raise Thor::Error, e.message
      ensure
        finish_rebuild_card(card, outcome)
        restart_readers(config, log, !outcome.nil?)
        close_rebuild_log(config, log, outcome)
      end

      # `nabu rebuild --resume` (Rebuild#resume): the latest full run that
      # stopped after its loads, continued under its own row — its own log
      # and card, the same tail; nothing dropped, no census (the one taken
      # before the first process's drop is the verification's baseline).
      def resume_full_rebuild(config, registry, rebuilder)
        digest = derivation_code_digest
        refusal = resume_refusal(config, digest)
        raise Thor::Error, "rebuild --resume: #{refusal}" if refusal

        say_changed_outside(config)

        silver = Nabu::Ops::SilverLemmaStages.languages(config)
        log = Nabu::Ops::RunLog.open(kind: "rebuild")
        outcome = nil
        say "rebuild --resume log → #{log.path}  (follow it with: tail -f #{log.path})"
        log.line(RESUME_HEAD)
        Nabu::Store.assert_writable!(config.catalog_path) if File.file?(config.catalog_path)
        card = start_rebuild_card(config, log: log)
        result = supervised_index_write(config, label: "rebuild --resume",
                                                estimate: watcher_estimate(config, kind: "rebuild"),
                                                arm_kill: false, log: log, quiet_every: REBUILD_QUIET_TICK) do
          reporter = beating(log.tee(progress_reporter), card)
          tail = rebuild_tail(config, registry, silver, reporter: reporter, log: log)
          rebuilder.resume(progress: narrated_fulltext(reporter, config), tail: tail, code_digest: digest)
        end
        finish_progress
        log.close_stage
        outcome = "rebuild --resume COMPLETED — the full rebuild's remaining stages ran, indexed " \
                  "#{result.indexed} passages#{tail_words(config, silver)} — nothing is left to run"
        log.line(outcome)
        say outcome
      rescue Nabu::Error => e
        raise Thor::Error, e.message
      ensure
        finish_rebuild_card(card, outcome)
        close_rebuild_log(config, log, outcome)
      end

      # Why the latest full run cannot be resumed, read before any log or
      # card is opened; nil when it can.
      def resume_refusal(config, digest)
        return "no rebuild on record (no ledger at #{config.history_path})" unless File.file?(config.history_path)

        ledger = Nabu::Store.connect(config.history_path, readonly: true)
        Nabu::Store::RebuildRuns.resumable(ledger, code_digest: digest).refusal
      ensure
        ledger&.disconnect
      end

      # The content digest of the derivation code on disk now
      # (Ops::StampTouch#content_digest — committed or not); nil when it
      # cannot be read (the resume then falls back to the commit).
      def derivation_code_digest
        seam = self.class.rebuild_tail_seams[:code_digest]
        return seam.call if seam

        require_relative "../ops/stamp_touch"
        Nabu::Ops::StampTouch.new(repo_dir: Nabu::DerivationFingerprint::PROJECT_DIR).content_digest.freeze
      rescue Nabu::Error, SystemCallError
        nil
      end

      # A resume on code changed outside the digest since the run's commit
      # (the tail, the command, documentation) is allowed; it is named.
      def say_changed_outside(config)
        ledger = Nabu::Store.connect(config.history_path, readonly: true)
        sha = ledger[Nabu::Store::RebuildRuns::TABLE].where(mode: "full").order(Sequel.desc(:id)).get(:git_sha)
        return if sha.nil?

        seam = self.class.rebuild_tail_seams[:changed_outside]
        outside = if seam
                    seam.call(sha)
                  else
                    require_relative "../ops/stamp_touch"
                    Nabu::Ops::StampTouch.new(repo_dir: Nabu::DerivationFingerprint::PROJECT_DIR).touched(sha).outside
                  end
        say "resuming on changed code outside the digest: #{outside.size} file(s)" if outside.any?
      rescue Nabu::Error, Sequel::DatabaseError
        nil
      ensure
        ledger&.disconnect
      end

      # The tail of a full run (Ops::RebuildTail): one projection stage per
      # lane of the lemma shelf, then the form tables, and the closing
      # stages. Each stage's lines go to the run log and the terminal.
      def rebuild_tail(config, registry, silver, reporter:, log:, etas: {})
        out = lambda do |line|
          log&.line(line)
          say line
        end
        lanes = silver_tail(config, silver, reporter: reporter, out: out, etas: etas)
        seams = self.class.rebuild_tail_seams
        Nabu::Ops::RebuildTail.new(config: config, registry: registry, out: out,
                                   verify_seams: seams.fetch(:verify, {}), backup_seams: seams.fetch(:backup, {}))
                              .stages(lanes: lanes)
      end

      # One Rebuild::TailStage per lane of the shelf: the pass
      # `lemma-enrich LANG --index-only` runs, announced with its price,
      # timed into the ledger by the pass itself.
      def silver_tail(config, languages, reporter:, out:, etas:)
        return [].tap { out.call(Nabu::Ops::SilverLemmaStages.nothing_line(config)) } if languages.empty?

        shelf = Nabu::Ops::SilverLemmaStages.shelf(config)
        languages.map do |language|
          work = ->(_context) { project_silver_tail(config, shelf, language, reporter, out, etas[language]) }
          Nabu::Rebuild::TailStage.new(key: Nabu::Ops::SilverLemmaStages.stage(language).to_sym,
                                       group: :projection, work: work)
        end
      end

      def project_silver_tail(config, shelf, language, reporter, out, eta)
        ledger = Nabu::Store::Ledger.open!(config.history_path)
        project_silver_lane(config, shelf, language, ledger: ledger, reporter: reporter, out: out,
                                                     kind: "rebuild", eta: eta)
      ensure
        ledger&.disconnect
      end

      # The outcome line's words for the tail: the lanes projected and the
      # verification's verdict (kept on the run row).
      def tail_words(config, silver)
        projected = silver.empty? ? "" : ", silver lemmas projected (#{silver.join(', ')})"
        ledger = Nabu::Store.connect(config.history_path, readonly: true)
        verdict = ledger[Nabu::Store::RebuildRuns::TABLE].order(Sequel.desc(:id)).get(:verdict)
        "#{projected}#{", #{verdict}" if verdict}"
      rescue Sequel::DatabaseError
        projected
      ensure
        ledger&.disconnect
      end

      # The run log's last line when the run did not complete: where it
      # stopped, and `--resume` when its loads had finished.
      def close_rebuild_log(config, log, outcome)
        return unless log

        unless outcome
          log.close_stage
          log.line(incomplete_line(config, $ERROR_INFO&.message || "interrupted"))
        end
        log.close
      end

      # The planned stages a resume would run: the planned set less the
      # done ones, in order.
      def stages_left(ledger, id)
        planned = JSON.parse(ledger[Nabu::Store::RebuildRuns::TABLE].where(id: id).get(:planned_stages).to_s)
        planned - Nabu::Store::RebuildRuns.done_stages(ledger, id)
      rescue JSON::ParserError
        []
      end

      def incomplete_line(config, message)
        ledger = Nabu::Store.connect(config.history_path, readonly: true) if File.file?(config.history_path)
        resumable = ledger && Nabu::Store::RebuildRuns.resumable(ledger)
        if resumable && resumable.refusal.nil?
          left = stages_left(ledger, resumable.id)
          return "rebuild did NOT complete (#{message}) — every stage before it is built; " \
                 "`bin/nabu rebuild --resume` runs the rest#{": #{left.join(', ')} only" if left.any?}"
        end

        "rebuild did NOT complete (#{message}) — the ledger's rebuild run row stays open; " \
          "#{resumable&.refusal || 'no resume is possible'}"
      rescue Sequel::DatabaseError
        "rebuild did NOT complete (#{message}) — re-run `bin/nabu rebuild`"
      ensure
        ledger&.disconnect
      end

      # The indexer announces the shelf mid-run and projects nothing; the
      # line right after it says this command projects it next. +silver+
      # empty: the reporter unchanged.
      def announce_silver_next(reporter, silver)
        return reporter if silver.empty?

        reporter.with(on_stage: lambda { |label, eta|
          reporter.on_stage&.call(label, eta)
          reporter.note(Nabu::Ops::SilverLemmaStages.next_line(silver)) if label.start_with?("silver lemmas: shelf")
        })
      end

      # The preflight's price of each projection stage, by language, as
      # the estimate its stage line announces.
      def silver_etas(forecast)
        forecast.stages.each_with_object({}) do |stage, etas|
          language = stage.corpus && Nabu::Ops::SilverLemmaStages.language_of(stage.stage)
          next unless language && stage.priced?

          etas[language] = Nabu::Eta::Estimate.new(seconds: stage.seconds, basis_seconds: stage.seconds,
                                                   basis_rows: stage.rows)
        end
      end

      # The dry run's one line on the shelf.
      def silver_plan_line(config, silver)
        return Nabu::Ops::SilverLemmaStages.nothing_line(config) if silver.empty?

        "silver lemmas: the run ends by projecting the local-lemmas shelf — #{silver.join(', ')} " \
          "(one stage each, priced above; the pass of `lemma-enrich LANG --index-only`)"
      end

      # Project every lane in +languages+ through lemma_index_only — the
      # pass `lemma-enrich LANG --index-only` runs — each a stage of the
      # run: announced with its price, its progress on +reporter+ (and so
      # in the run log), its lines in the log and on the terminal, its
      # wall time recorded under +kind+ (Ops::SilverLemmaStages). A failed
      # projection fails the run: the ledger's run row reads incomplete
      # with the error, and the error propagates. No lane: one line.
      def rebuild_silver_lemmas(config, languages, reporter:, kind:, log: nil, etas: {})
        out = lambda do |line|
          log&.line(line)
          say line
        end
        return out.call(Nabu::Ops::SilverLemmaStages.nothing_line(config)) if languages.empty?

        shelf = Nabu::Ops::SilverLemmaStages.shelf(config)
        ledger = Nabu::Store::Ledger.open!(config.history_path)
        Nabu::Ops::SilverLemmaStages.plan!(ledger, languages)
        languages.each do |language|
          project_silver_lane(config, shelf, language, ledger: ledger, reporter: reporter, out: out, kind: kind,
                                                       eta: etas[language])
        end
      ensure
        ledger&.disconnect
      end

      def project_silver_lane(config, shelf, language, ledger:, reporter:, out:, kind:, eta: nil)
        reporter.stage("#{Nabu::Ops::SilverLemmaStages.label(language)} — projecting the local-lemmas shelf " \
                       "into the index", eta: eta)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        result = lemma_index_only(config, shelf, language, progress: reporter, out: out)
        Nabu::Ops::SilverLemmaStages.record!(ledger, kind: kind, language: language,
                                                     seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started,
                                                     rows: result.passages_indexed)
        done = true
      rescue Nabu::Error => e
        raise Thor::Error, "rebuild: the silver-lemma projection of #{language} failed — #{e.message}"
      ensure
        # Whatever stopped the pass (an error, an interrupt), the run row
        # must not read complete.
        unless done
          Nabu::Ops::SilverLemmaStages.fail!(ledger, $ERROR_INFO || Nabu::Error.new("interrupted"), language: language)
        end
      end

      # The run-card gateway over this instance's local/runs/.
      def run_cards(config) = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir))

      # The rebuild's run card (kind "rebuild", scope "corpus"), written
      # once the preflight has cleared it: the preflight's summed price
      # when any stage is priced, the run log, no declared heartbeat (a
      # corpus stage can run for hours without a progress event, so the
      # card never reads stalled; its heartbeat still moves on stage and
      # load ticks). The Recorder never fails the run; a card it cannot
      # write costs one line on stderr and in the run log.
      def start_rebuild_card(config, log: nil, forecast: nil)
        card = Nabu::Ops::RunCards::Recorder.new(cards: run_cards(config), warn: lambda { |line|
          warn(line)
          log&.line(line)
        })
        priced = forecast&.priced&.any?
        note = priced ? "preflight: summed over #{forecast.priced.size} of #{forecast.stages.size} stages" : nil
        card.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, log: log&.path,
                    started_by: Nabu::Ops::RunCards.started_by, price_seconds: priced ? forecast.total : nil,
                    price_note: note)
        card
      end

      # The card's end: finished (exit 0) with the outcome line; an
      # interrupt reads stopped; anything else finished with exit 1.
      def finish_rebuild_card(card, outcome)
        return if card.nil?
        return card.finish!(state: "finished", exit_status: 0, result: outcome) if outcome

        error = $ERROR_INFO
        if error.is_a?(SignalException) # Interrupt included
          card.finish!(state: "stopped", exit_status: 130, result: "rebuild interrupted (#{error.class})")
        else
          card.finish!(state: "finished", exit_status: 1,
                       result: "rebuild did NOT complete (#{error&.message || 'interrupted'})")
        end
      end

      # The BEFORE picture `rake rebuild:verify` compares against, taken
      # by the rebuild itself before anything is dropped (Ops::RebuildCensus
      # — O(1) aggregate reads plus one grouped dictionary pass). Never
      # fails the rebuild: a box with no catalog yet, a pre-054 catalog or
      # a census already written this second is said in the log and the
      # run goes on.
      def rebuild_census(config, log)
        unless File.file?(config.catalog_path)
          return log.line("census: skipped — no catalog to census yet (a first build)")
        end

        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        ledger = (Nabu::Store.connect(config.history_path, readonly: true) if File.file?(config.history_path))
        path, census = Nabu::Ops::RebuildCensus.capture!(catalog: catalog, db_dir: config.db_dir,
                                                         local_dir: config.local_dir, ledger: ledger)
        log.line("census → #{path}")
        log.line(Nabu::Ops::RebuildCensus.summary(census, path))
        say "census → #{path}"
      rescue Nabu::Ops::RebuildCensus::Refused, Sequel::DatabaseError => e
        log.line("census: NOT taken — #{e.message.lines.first.to_s.strip}; rake rebuild:verify compares against " \
                 "the newest earlier census")
      ensure
        catalog&.disconnect
        ledger&.disconnect
      end

      # The fulltext stage told source by source (Ops::FulltextNarration):
      # the source positions are read from the catalog, read-only, the
      # moment the stage opens.
      def narrated_fulltext(reporter, config)
        runs = lambda do
          catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
          Nabu::Ops::FulltextNarration.runs(catalog)
        ensure
          catalog&.disconnect
        end
        Nabu::Ops::FulltextNarration.wrap(reporter, runs: runs, verbose: options[:verbose])
      end

      # Each source load's stage announces the price the preflight printed
      # (its latest FULL load — RebuildPreflight#later_full_sync), so the
      # log line and the index watcher's OVERRUN clock read one figure.
      # Every other stage keeps the estimate the run looked up itself.
      def priced_loads(reporter, etas)
        reporter.with(on_stage: ->(label, eta) { reporter.on_stage&.call(label, etas.fetch(label, eta)) })
      end

      # +reporter+ with the card's heartbeat on every stage and load tick
      # (the Recorder throttles the writes).
      def beating(reporter, card)
        reporter.with(
          on_stage: lambda { |label, eta|
            card.beat!
            reporter.on_stage&.call(label, eta)
          },
          on_load_tick: lambda { |processed, errored|
            card.beat!
            reporter.on_load_tick&.call(processed, errored)
          }
        )
      end

      # Render `verify`: one line per source (OK with a count, or FAILED with
      # its itemized issues), then any never-synced skips, then a verdict.
      def print_verify(result)
        result.outcomes.each { |outcome| print_verify_outcome(outcome) }
        result.skips.each { |skip| say "  skip    #{skip.slug} (no canonical data — never synced)" }
        say(result.clean? ? "All canonical documents verified against the catalog." : "Integrity check FAILED.")
      end

      def print_verify_outcome(outcome)
        if outcome.ok?
          say "  OK      #{outcome.slug}  (#{pluralize(outcome.verified, 'document')} verified)"
        else
          say "  FAILED  #{outcome.slug}  (#{outcome.verified} checked, #{pluralize(outcome.issues.size, 'issue')})"
          outcome.issues.each { |issue| say "    #{format_verify_issue(issue)}" }
        end
      end

      def format_verify_issue(issue)
        case issue.kind
        when :mismatch
          "MISMATCH    #{issue.urn}  stored #{issue.detail.fetch(:stored)[0, 12]} != " \
          "recomputed #{issue.detail.fetch(:recomputed)[0, 12]}  (#{issue.canonical_path})"
        when :missing
          "MISSING     #{issue.urn}  (#{issue.canonical_path})"
        when :unparseable
          "UNPARSEABLE #{issue.urn}  #{issue.detail}  (#{issue.canonical_path})"
        end
      end

      def verify_failure_summary(result)
        "verify: #{pluralize(result.issues.size, 'document')} failed the integrity check"
      end

      # Render `backup`: the target + generation banner, one line per section
      # (name, status, files/size/new bytes/duration or the failure detail,
      # and its verification), the instance homes carried, the retention,
      # then a summary.
      def print_backup(result)
        generation = File.basename(result.generation.to_s)
        head = result.dry_run ? "Backup plan (dry run — nothing changes)" : "Backup"
        say "#{head} → #{result.target}  generation #{generation}"
        result.sections.each { |section| say "  #{format_backup_section(section, result.checks[section.name])}" }
        say "  #{backup_homes_line(result.homes)}"
        say "  #{backup_space_line(result)}" if result.dry_run
        say "  retention: removed #{result.pruned.join(', ')}" if result.pruned.any?
        say "  #{backup_summary(result)}"
      end

      def format_backup_section(section, check)
        label = section.name.ljust(10)
        case section.status
        when :ok
          linked = section.base ? ", new #{human_bytes(section.need)}" : ""
          "#{label} #{section.status.to_s.ljust(8)} #{pluralize(section.files, 'file')}, " \
            "#{human_bytes(section.bytes)}#{linked}  (#{format('%.2fs', section.duration)})#{check_words(check)}"
        when :skipped
          "#{label} #{'skipped'.ljust(8)} #{section.detail} (#{section.source})"
        else
          "#{label} #{'FAILED'.ljust(8)} #{section.detail}"
        end
      end

      def check_words(check)
        return "" if check.nil?
        return "  ✓ verified#{changed_words(check)}" if check.clean?

        shown = check.mismatches.first(3).join(", ")
        "  ✗ #{pluralize(check.mismatch_count, 'file')} differ from the live tree (#{shown})"
      end

      def changed_words(check)
        check.changed.positive? ? " (#{pluralize(check.changed, 'file')} changed during the copy)" : ""
      end

      # The non-derivable homes under local/ this copy carries, by size.
      def backup_homes_line(homes)
        present = homes.select(&:present).map { |home| "#{home.name} #{human_bytes(home.bytes)}" }
        absent = homes.reject(&:present).map(&:name)
        line = "instance homes carried: #{present.join(' · ')}"
        absent.empty? ? line : "#{line} (not on this box: #{absent.join(', ')})"
      end

      def backup_space_line(result)
        free = result.free ? "#{human_bytes(result.free)} free on the target's volume" : "free space unreadable"
        "space: the new generation needs ≈ #{human_bytes(result.need)}; #{free}"
      end

      def backup_summary(result)
        verb = result.dry_run ? "would back up" : "backed up"
        base = "#{verb} #{pluralize(result.files, 'file')}, #{human_bytes(result.bytes)} " \
               "(#{human_bytes(result.need)} new) in #{format('%.2fs', result.duration)}"
        return "#{base} — #{pluralize(result.failed.size, 'section')} FAILED" if result.failed.any?
        return "#{base} — OK" if result.dry_run
        return "#{base} — copy NOT verified; the generation is kept but not counted" unless result.verified?

        "#{base} — verified, OK"
      end

      def backup_failure_summary(result)
        failed = result.failed
        return "backup: the copy differs from the live tree — not counted as a backup" if failed.empty?

        "backup: #{pluralize(failed.size, 'section')} failed — #{failed.map(&:name).join(', ')}"
      end

      # `backup --status`: the ledger's latest runs, each copy's verdict
      # and the generations on the target; exit 1 when a copy is overdue.
      def backup_status(config)
        ledger = open_ledger(config)
        target = options[:to] ? File.expand_path(options[:to]) : config.backup_target
        rows = Nabu::Store::BackupRuns.recent(ledger, limit: 10)
        say rows.empty? ? "backup runs: none on record" : "backup runs (newest first):"
        rows.each { |row| say "  #{format_backup_row(row)}" }
        print_generations(target)
        say "⚠ backup: no ledger on this box — no backup on record" if ledger.nil?
        alarms = ledger ? Nabu::Store::BackupRuns.alarms(ledger, transfer_target: config.transfer_target) : []
        alarms.each { |alarm| say alarm.line }
        loud = alarms.select(&:loud?)
        raise Thor::Error, "backup --status: no backup on record" if ledger.nil?
        return if loud.empty?

        labels = loud.map { |alarm| Nabu::Store::BackupRuns::LABELS.fetch(alarm.kind) }
        raise Thor::Error, "backup --status: #{labels.join(' and ')} overdue"
      ensure
        ledger&.disconnect
      end

      def format_backup_row(row)
        verdict = row[:verified] ? "verified" : "not verified"
        size = row[:bytes] ? "#{human_bytes(row[:bytes])}, " : ""
        notes = row[:notes].to_s.empty? ? "" : " — #{row[:notes].to_s.lines.first.to_s.strip[0, 100]}"
        "#{row[:started_at].to_s[0, 10]}  #{row[:kind].ljust(8)} #{row[:status].ljust(9)} #{size}#{verdict} → " \
          "#{row[:target]}#{" (#{row[:generation]})" if row[:generation]}#{notes}"
      end

      def print_generations(target)
        return say("generations: no target configured") if target.nil?

        generations = Nabu::Backup::Generations.new(target)
        names = generations.all
        return say("generations at #{target}: none (or the volume is not mounted)") if names.empty?

        say "generations at #{File.join(target, Nabu::Backup::Generations::DIRNAME)}:"
        names.reverse_each do |name|
          marker = generations.marker(name)
          state = if marker.nil? then "unfinished"
                  elsif marker["verified"] then "verified"
                  else "NOT verified"
                  end
          size = marker && marker["bytes"] ? " · #{human_bytes(marker['bytes'])}" : ""
          say "  #{name}  #{state}#{size}"
        end
      end

      def human_bytes(bytes)
        units = %w[B KB MB GB TB]
        size = bytes.to_f
        unit = 0
        while size >= 1024 && unit < units.size - 1
          size /= 1024
          unit += 1
        end
        unit.zero? ? "#{bytes} B" : "#{format('%.1f', size)} #{units[unit]}"
      end

      # rebuild --incremental (P36-1): dirty sources re-derive through the
      # rebuild replay seam + per-source index refresh; clean ones are
      # skipped on their derivation stamp. Refusals (schema drift, orphan
      # rows, no catalog) are loud exit-1 errors — full rebuild required.
      # --parse-workers wins over the rebuild.parse_workers setting; nil
      # (neither given) lets Rebuild take the pool default.
      def rebuild_parse_workers(config)
        workers = options[:parse_workers]
        return config.parse_workers if workers.nil?
        raise Thor::Error, "--parse-workers must be at least 1 (got #{workers})" unless workers.to_i >= 1

        workers.to_i
      end

      def rebuild_incremental(config, registry, parse_workers)
        if options[:trust_derivations] && !Nabu::CodeVoucher.new.able?
          say "WARNING: --trust-derivations is INERT — the adapters tree has uncommitted " \
              "changes, so git cannot vouch for any source and every drift will REPLAY " \
              "(hours, not minutes). Commit or stash first, then re-run.", :yellow
        end
        incremental = Nabu::IncrementalRebuild.new(config: config, registry: registry,
                                                   trust_stages: options[:trust_stages],
                                                   trust_derivations: options[:trust_derivations],
                                                   full_links: options[:full_links],
                                                   parse_workers: parse_workers)
        if options[:dry_run]
          plan = incremental.plan(progress: progress_reporter)
          finish_progress
          return print_incremental_plan(plan, config)
        end

        explain_command(:rebuild_incremental)
        # Unpriced on its card: the only ledger estimate is the full
        # rebuild's, an upper bound rather than this run's price.
        card = start_rebuild_card(config)
        result = supervised_index_write(config, label: "rebuild --incremental",
                                                estimate: watcher_estimate(config, kind: "rebuild"),
                                                arm_kill: false) do
          reporter = beating(progress_reporter, card)
          # The run's own tail: the owed lanes of the lemma shelf and the
          # form tables before its planner statistics, the library state
          # as its last stage.
          lanes = Nabu::Rebuild::TailStage.new(
            key: :silver_lemmas, group: :projection,
            work: ->(context) { incremental_silver_lemmas(config, context.outcomes.map(&:slug), reporter) }
          )
          tail = Nabu::Ops::RebuildTail.new(config: config, registry: registry, out: ->(line) { say line })
                                       .stages(lanes: [lanes], mode: :incremental)
          incremental.run(progress: reporter, tail: tail)
        end
        finish_progress
        print_incremental_result(result)
        outcome = "rebuild --incremental COMPLETED"
      rescue Nabu::Error => e
        raise Thor::Error, e.message
      ensure
        finish_rebuild_card(card, outcome)
      end

      # The incremental run keeps the index, so a lane keeps its silver
      # rows unless the run dropped them (Ops::SilverLemmaStages#owed: a
      # whole-index re-derivation, or a replayed source carrying the
      # lane's language) — those lanes are projected again as the run's
      # last stages; the others are said to be kept. nil when no lane was
      # projected (the run's planner statistics then need not follow it).
      def incremental_silver_lemmas(config, replayed, reporter)
        languages = Nabu::Ops::SilverLemmaStages.languages(config)
        if languages.empty?
          rebuild_silver_lemmas(config, [], reporter: reporter, kind: "incremental")
          return nil
        end

        owed = silver_owed(config, languages, replayed)
        (languages - owed.map(&:language)).each do |language|
          say "#{Nabu::Ops::SilverLemmaStages.label(language)}: kept — the run dropped none of its rows"
        end
        owed.each { |item| say "#{Nabu::Ops::SilverLemmaStages.label(item.language)}: projected again — #{item.reason}" }
        return nil if owed.empty?

        rebuild_silver_lemmas(config, owed.map(&:language), reporter: reporter, kind: "incremental")
        owed
      end

      def silver_owed(config, languages, replayed)
        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
        Nabu::Ops::SilverLemmaStages.owed(catalog: catalog, fulltext: fulltext, languages: languages,
                                          replayed: replayed)
      ensure
        catalog&.disconnect
        fulltext&.disconnect
      end

      # --dry-run --incremental: the owner's planning view — one clean/dirty
      # verdict per source, nothing touched.
      def print_incremental_plan(plan, config)
        say "Dry run — nothing will change."
        raise Thor::Error, "cannot rebuild incrementally: #{plan.refusal}" if plan.refusal

        say "Incremental rebuild against #{plan.db_path}:"
        say "  BUILDERS dirty — timeline/facets re-run (builder code changed)" if plan.builders_dirty
        say "  INDEX dirty — full fulltext re-derivation (index code changed)" if plan.index_dirty
        say "  #{incremental_silver_plan_line(config, plan.index_dirty)}"
        plan.verdicts.each do |verdict|
          case verdict.state
          in :clean then say "  clean   #{verdict.slug} (stamp #{verdict.stamp_short})"
          in :dirty then say "  dirty   #{verdict.slug} (#{verdict.drift_label})"
          in :skip then say "  skip    #{verdict.slug} (no canonical data)"
          end
        end
      end

      # The incremental dry run's one line on the shelf.
      def incremental_silver_plan_line(config, index_dirty)
        languages = Nabu::Ops::SilverLemmaStages.languages(config)
        return Nabu::Ops::SilverLemmaStages.nothing_line(config) if languages.empty?
        if index_dirty
          return "silver lemmas: #{languages.join(', ')} projected again at the end (the index is re-derived whole)"
        end

        "silver lemmas: #{languages.join(', ')} — a lane is projected again at the end only where the run " \
          "drops its rows (a replayed source carrying its language)"
      end

      def print_incremental_result(result)
        say "Incremental rebuild against #{result.db_path}:"
        result.cleans.each { |clean| say "  #{clean.slug} clean (stamp #{clean.stamp_short})" }
        result.trusted.each { |item| say "  #{item.slug} trusted (re-stamped #{item.stamp_short} — no replay)" }
        result.outcomes.each { |outcome| say "  #{format_report(outcome.slug, outcome.report)}" }
        result.skips.each { |skip| say "  skip    #{skip.slug} (no canonical data — never synced)" }
        print_outcome_warnings(result)
        summary = "  re-derived #{result.outcomes.size}, clean #{result.cleans.size}, " \
                  "skipped #{result.skips.size}"
        summary += ", trusted #{result.trusted.size}" if result.trusted.any?
        say summary
        say "  indexed #{result.indexed} passages" if result.indexed
        print_links_stage(result.links)
        result.link_failures.each do |failure|
          say "  WARNING: links re-mine failed for #{failure} — the links db has this gap", :yellow
        end
        print_analyzed(result.analyzed)
      end

      # The links stage's verdict line (LinkStamps::Outcome#summary); a
      # self-check drift is an incident — red, never folded into the line.
      def print_links_stage(links)
        return if links.nil?

        say "  #{links.summary}", links.drift.empty? ? nil : :red
        links.drift.each do |line|
          say "  LINKS DRIFT: #{line} — a stamp lied; the fresh mine is kept", :red
        end
      end

      # --dry-run: report the plan, touch nothing.
      def print_plan(plan)
        say "Dry run — nothing will change."
        say "Would drop catalog db: #{plan.db_path} (#{plan.db_exists ? 'exists' : 'absent'})"
        plan.items.each do |slug, action|
          say(action == :replay ? "  replay  #{slug}" : "  skip    #{slug} (no canonical data)")
        end
      end

      # Real run: per-source counts, skips, warnings, then a grand total.
      def print_result(result)
        existed = result.db_existed ? "" : " (did not exist)"
        say "Dropped catalog db: #{result.db_path}#{existed}"
        result.outcomes.each { |outcome| say "  #{format_report(outcome.slug, outcome.report)}" }
        result.skips.each { |skip| say "  skip    #{skip.slug} (no canonical data — never synced)" }
        # DELTA-aware (P18-7): silence when a source's errored count matches its
        # recorded ledger baseline; a change (or first recording) speaks.
        print_outcome_warnings(result)
        say "  #{format_report('TOTAL', total_report(result))}"
        say "  indexed #{result.indexed} passages"
        if result.axes
          say "  dated/placed #{result.axes.total} documents " \
              "(hgv #{result.axes.hgv}, goo300k #{result.axes.goo300k}, imp #{result.axes.imp}, " \
              "oracc #{result.axes.oracc}, torot #{result.axes.torot}, coptic #{result.axes.coptic}, " \
              "edh #{result.axes.edh}, damaskini #{result.axes.damaskini}, corph #{result.axes.corph}, " \
              "riig #{result.axes.riig}, tla-hf #{result.axes.tla_hf}, aes #{result.axes.aes}, " \
              "ceipom #{result.axes.ceipom}, " \
              "isicily #{result.axes.isicily}, " \
              "open-etruscan #{result.axes.open_etruscan}, " \
              "lexlep #{result.axes.lexlep}, tir #{result.axes.tir}, " \
              "iip #{result.axes.iip}, cdli #{result.axes.cdli}, " \
              "rundata #{result.axes.rundata}, openiti #{result.axes.openiti})"
        end
        print_links_stage(result.links)
        result.link_failures.each do |failure|
          say "  WARNING: links re-mine failed for #{failure} — the links db has this gap", :yellow
        end
        print_analyzed(result.analyzed)
        return unless result.facets&.rows&.positive? # zero-signal silence (compact rule)

        say "  facets #{result.facets.rows} rows across #{result.facets.documents} documents"
      end

      # The P36-0 profile table: every source's load and every corpus stage,
      # heaviest first with its share of the grand total, then a stage-share
      # summary (parse/insert inside load; corpus index total) — the numbers
      # that tier P36-2 (bulk load) vs P36-3 (parallel parse). Print-only:
      # the profile is in-memory observability, never persisted, so `nabu
      # rebuild` regenerates it wholesale every run.
      def print_profile(profile)
        return if profile.nil? || profile.empty?

        width = [profile.rows.map { |label, _, _| label.to_s.length }.max || 0, 18].max
        say ""
        say "Rebuild profile — wall time by stage (heaviest first):"
        profile.rows.each do |label, secs, share|
          say format("  %-#{width}s  %10s  %5.1f%%", label, format_duration(secs), share * 100)
        end
        say "  #{'-' * (width + 20)}"
        say format("  %-#{width}s  %10s   (of load)", "parse (+fold)", format_duration(profile.parse_total))
        say format("  %-#{width}s  %10s   (of load)", "insert", format_duration(profile.insert_total))
        say format("  %-#{width}s  %10s", "load total", format_duration(profile.load_total))
        say format("  %-#{width}s  %10s", "corpus index total", format_duration(profile.index_total))
        say format("  %-#{width}s  %10s", "GRAND TOTAL", format_duration(profile.grand_total))
        say "  note: fts+lemma is one fused pass; parse/insert are per-document samples inside load."
        say "  note: text-normalization/fold (search_form) runs at Passage build, so it is inside parse."
      end

      # One WARNING line per Rebuild::Outcome#warning_lines entry: the
      # quarantine delta and the parse settlement (withdrawn-by-parse count,
      # a tripped parse breaker in red).
      def print_outcome_warnings(result)
        outcome_warning_lines(result).each { |line, colour| say line, colour }
      end

      # The text seam (test/cli_warning_lines_test.rb): [line, colour] pairs.
      def outcome_warning_lines(result)
        result.warnings.flat_map do |outcome|
          outcome.warning_lines.map do |line|
            ["  WARNING: #{outcome.slug} #{line}", line.start_with?("PARSE BREAKER") ? :red : :yellow]
          end
        end
      end

      def format_report(label, report)
        "#{label.ljust(24)} +#{report.added} added  ~#{report.updated} updated  " \
          "=#{report.skipped} skipped  -#{report.withdrawn} withdrawn  !#{report.errored} errored" \
          "#{format_collided(report)}"
      end

      def total_report(result)
        reports = result.outcomes.map(&:report)
        Nabu::Store::LoadReport.new(
          added: reports.sum(&:added), updated: reports.sum(&:updated),
          skipped: reports.sum(&:skipped), withdrawn: reports.sum(&:withdrawn),
          errored: reports.sum(&:errored), skipped_by_rule: reports.sum(&:skipped_by_rule),
          collided: reports.sum(&:collided)
        )
      end

      # --remote (P5-3): the no-clone upstream probe. Pins + baselines live in
      # the history ledger (P7-1), which the probe writes (baseline recording),
      # so this is a write path: create + migrate + lift. Its own exit-1 raise.
      def run_remote_health
        config = Nabu::Config.load
        registry = Nabu::SourceRegistry.load(config.sources_path)
        catalog = open_catalog(config)
        view = focus_view(config, registry, catalog: catalog)
        catalog&.disconnect
        warn_focus_drift(view)
        ledger = open_or_create_ledger(config)
        report = Nabu::Health::RemoteProbe.new(
          registry: view.registry, ledger: ledger, canonical_dir: config.canonical_dir
        ).run(progress: remote_health_ticker)
        $stderr.print("\r\e[K") if $stderr.tty? # clear the ticker before the table
        print_remote_health(report)
        print_focus_note(view, view.registry_hidden_slugs)
        # A gone upstream is the only red finding; the table is already on stdout,
        # so raise for the exit-1 signal (Thor prints the summary to stderr).
        raise Thor::Error, remote_health_failure(report) if report.any_gone?
      ensure
        ledger&.disconnect
      end

      # The transient probe ticker (P31 rider — the same owner ask as the
      # P28-5 rebuild progress): on a TTY, one stderr line naming the source
      # currently on the wire, overwritten in place and cleared before the
      # table prints. Non-TTY prints nothing — the table already lists every
      # source, and pipes stay clean (compact-output convention).
      def remote_health_ticker
        return nil unless $stderr.tty?

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        lambda do |slug, index, total|
          elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
          suffix = elapsed >= 1 ? format(" %ds", elapsed) : ""
          $stderr.print(ProgressLine.render(lead: "  probing #{index}/#{total} ", label: "#{slug}…", tail: suffix))
        end
      end

      # --backfill-pins (P15-7): record ledger pins for sources synced before
      # the pins ledger existed (P7) — the ones that read "unpinned". No
      # network, read-only on canonical/ (a local git rev-parse / state-file
      # read); writes ONLY the ledger pins, idempotently. A write path, so the
      # ledger is opened + migrated + lifted like the remote probe's.
      def run_backfill_pins
        config = Nabu::Config.load
        registry = Nabu::SourceRegistry.load(config.sources_path)
        ledger = open_or_create_ledger(config)
        recorded = Nabu::Health::RemoteProbe.new(
          registry: registry, ledger: ledger, canonical_dir: config.canonical_dir
        ).backfill_pins
        print_backfill(recorded)
      ensure
        ledger&.disconnect
      end

      def print_backfill(recorded)
        if recorded.empty?
          return say("backfill-pins: nothing to backfill — every synced source already carries its ledger pin.")
        end

        width = recorded.map { |row| row.slug.length }.max
        recorded.each do |row|
          say "#{row.slug.ljust(width)}  pinned #{row.sha[0, 12]}  (#{backfill_origin(row.origin)})"
        end
        say "backfill-pins: recorded #{pluralize(recorded.size, 'pin')} " \
            "(ledger only; canonical/ untouched, no network)."
      end

      def backfill_origin(origin)
        origin == :git_clone ? "backfilled-from-local-clone" : "backfilled-from-state-file"
      end

      # --accept-creep (P43-0, D42-c): the owner reviewed a quarantine-creep
      # anomaly and accepts the source's CURRENT baseline. Durable by design —
      # the acceptance lives in the history ledger (migration 008), so a
      # rebuild never un-quiets a ruled-on alarm. A write path: create +
      # migrate + lift, its own ledger lifetime. The active-anomaly probe runs
      # BEFORE the acceptance lands (recording first would quiet the very
      # finding the honesty line reports on).
      def run_accept_creep(slug)
        config = Nabu::Config.load
        registry = Nabu::SourceRegistry.load(config.sources_path)
        if registry[slug].nil?
          raise Thor::Error, "accept-creep: unknown source '#{slug}' — not in #{config.sources_path}"
        end

        ledger = open_or_create_ledger(config)
        active = Nabu::Health::QuarantineBaseline.creep_finding(ledger, slug, path: config.creep_acceptances_path)
        accepted = Nabu::Health::QuarantineBaseline.accept!(ledger, slug, note: options[:note],
                                                                          path: config.creep_acceptances_path)
        if accepted.nil?
          raise Thor::Error, "accept-creep: no quarantine baseline recorded for '#{slug}' — nothing to accept " \
                             "(a baseline is recorded at the source's first ok sync or rebuild)"
        end
        say "accepted quarantine baseline #{accepted} for #{slug} — the creep alarm re-arms past #{accepted}"
        # Pre-accepting (no live anomaly, or one an earlier acceptance already
        # quiets to the info note) is allowed but never passes silently.
        say "(no active creep anomaly for #{slug} — recorded as a pre-acceptance)" if active.nil? || !anomaly?(active)
      ensure
        ledger&.disconnect
      end

      # --accept-shed (P102-1): the owner reviewed a withdrawal-creep
      # anomaly (a one-time upstream curation event) and accepts the source's
      # CURRENT shed count. Durable in local/config/shed_acceptances.yml (the
      # P70 posture — config only; shed is measured live from the catalog).
      # The active-anomaly probe runs BEFORE the acceptance lands.
      def run_accept_shed(slug)
        config = Nabu::Config.load
        registry = Nabu::SourceRegistry.load(config.sources_path)
        if registry[slug].nil?
          raise Thor::Error, "accept-shed: unknown source '#{slug}' — not in #{config.sources_path}"
        end

        catalog = open_catalog(config)
        raise Thor::Error, "accept-shed: no catalog — nothing to measure" if catalog.nil?

        source = Nabu::Store::Source.first(slug: slug)
        raise Thor::Error, "accept-shed: '#{slug}' has no documents in this catalog — nothing to accept" if source.nil?

        shed = Nabu::Store::Document.where(source_id: source.id)
                                    .where(Sequel.|({ withdrawn: true }, { retired_upstream: true }))
                                    .count
        total = Nabu::Store::Document.where(source_id: source.id).count
        active = Nabu::Health::ShedAcceptance.finding(
          plain: Nabu::Health::TrendRules.withdrawal_creep(shed: shed, total: total),
          acceptance: Nabu::Health::ShedAcceptance.latest(config.shed_acceptances_path, slug),
          shed: shed
        )
        Nabu::Health::ShedAcceptance.accept!(path: config.shed_acceptances_path, slug: slug,
                                             shed: shed, note: options[:note])
        say "accepted withdrawal shed #{shed}/#{total} for #{slug} — the creep alarm re-arms past #{shed}"
        say "(no active shed anomaly for #{slug} — recorded as a pre-acceptance)" if active.nil? || !anomaly?(active)
      ensure
        catalog&.disconnect
      end

      # A finding that affects (or warns toward) the exit code — as opposed to
      # an info-grade note like an already-quieted creep.
      def anomaly?(finding)
        finding.loud? || finding.soft?
      end

      # Bare health (P5-5): run-history trends + live golden replay, no network.
      # open_catalog binds the Store models the LocalCheck queries; open_ledger
      # binds the run history (absent ledger = empty history, honestly). Exit 1
      # on any loud finding (quarantine spike, >15% creep, a lost golden query);
      # soft warnings (collapse, 5–15% creep, stale) stay exit 0.
      def run_local_health
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        config = Nabu::Config.load
        registry = Nabu::SourceRegistry.load(config.sources_path)
        catalog = open_catalog(config)
        view = focus_view(config, registry, catalog: catalog)
        warn_focus_drift(view)
        fulltext = catalog ? open_fulltext(config) : nil
        ledger = open_ledger(config)
        report = Nabu::Health::LocalCheck.new(
          registry: view.registry, catalog: catalog, fulltext: fulltext, ledger: ledger,
          golden_queries: Nabu::Health::LocalCheck.golden_queries,
          canonical_dir: config.canonical_dir,
          creep_acceptances_path: config.creep_acceptances_path,
          shed_acceptances_path: config.shed_acceptances_path,
          workdir_resolver: config.method(:source_workdir),
          place_ref_errata_path: File.join(config.config_dir, "place_ref_errata.yml"),
          lects: Nabu::Lects.load_default(config: config),
          links_journal_path: config.links_path,
          mined_links_path: config.mined_links_path,
          backup_target: config.backup_target,
          transfer_target: config.transfer_target,
          space: -> { Nabu::Ops::SpaceForecast.verdict(config: config, ledger: ledger) },
          first_read: health_first_read(config)
        ).run
        seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        print_local_health(report, all: options[:all], seconds: seconds)
        announce_prepared_tables(catalog, config)
        print_focus_note(view, view.registry_hidden_slugs)
        # The ONE loud summary (P98-1): the quiet path said its
        # verdict inside print_local_health; the loud path raises it instead,
        # so exactly one summary line prints either way.
        raise Thor::Error, Nabu::Health::BoardView.verdict(report, seconds: seconds) if report.any_loud?
      ensure
        catalog&.disconnect
        fulltext&.disconnect
        ledger&.disconnect
      end

      # A never-synced source's first read, from the run cards and the run
      # requests (state files, no scan): running, asked, or nothing.
      def health_first_read(config)
        requests = Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(config.local_dir))
        Nabu::Health::LocalCheck.first_read(run_cards: run_cards(config).all, requests: requests.all)
      rescue Nabu::Ops::RunApprovals::Error
        nil
      end

      # Per-source trend rows (BoardView-filtered; --all = full board), then
      # the golden-replay section, then the single verdict (quiet path only —
      # the loud verdict rides the Thor::Error) and the probe hint.
      def print_local_health(report, all:, seconds:)
        print_source_health(report.sources, all: all)
        # Library-wide invariant findings (P18-7: pending migrations) — printed
        # only when present, so a green library shows nothing new here.
        report.global.each { |finding| say "#{finding_tag(finding)} #{finding.message}" }
        print_golden_health(report)
        say Nabu::Health::BoardView.verdict(report, seconds: seconds) unless report.any_loud?
        say "Hint: run `nabu health --remote` for the no-clone upstream probe."
      end

      def print_source_health(sources, all:)
        return say("No sources registered.") if sources.empty?

        width = sources.map { |source| source.slug.length }.max
        Nabu::Health::BoardView.visible(sources, all: all).each { |source| print_source_row(source, width) }
        say Nabu::Health::BoardView.rollup(sources) unless all
      end

      # A healthy source is one "ok" line; a flagged one repeats its slug column
      # blank for continuation findings so multi-finding sources stay aligned.
      def print_source_row(source, width)
        return say("#{source.slug.ljust(width)}  ok") if source.findings.empty?

        source.findings.each_with_index do |finding, index|
          label = index.zero? ? source.slug.ljust(width) : " " * width
          say "#{label}  #{finding_tag(finding)} #{finding.message}"
        end
      end

      def finding_tag(finding)
        { loud: "ANOMALY", soft: "warning", info: "note" }.fetch(finding.severity)
      end

      def print_golden_health(report)
        case report.corpus
        when :absent
          return say("golden replay: no corpus — run nabu sync or nabu rebuild")
        when :no_index
          return say("golden replay: no fulltext index — run nabu sync or nabu rebuild")
        end

        lost = report.golden.select(&:lost?)
        lost.each { |result| say "golden query lost: #{result.query}  (expected #{result.expect_urn})" }
        found = report.golden.count { |result| result.status == :found }
        skipped = report.golden.count { |result| result.status == :skipped }
        say "golden replay: #{found} found, #{lost.size} lost, #{skipped} skipped (source not in this corpus)"
      end

      # Render the remote probe: one aligned row per source (slug, liveness,
      # drift, license) plus any trailing detail, then a one-line summary.
      def print_remote_health(report)
        rows = report.rows
        return say("No sources registered.") if rows.empty?

        slug_w = rows.map { |row| row.slug.length }.max
        live_w = rows.map { |row| live_cell(row.liveness).length }.max
        drift_w = rows.map { |row| drift_cell(row.drift).length }.max
        rows.each do |row|
          line = "#{row.slug.ljust(slug_w)}  #{live_cell(row.liveness).ljust(live_w)}  " \
                 "#{drift_cell(row.drift).ljust(drift_w)}  #{license_cell(row.license)}#{health_detail(row)}"
          say line.rstrip
        end
        say remote_health_summary(report)
      end

      def live_cell(liveness)
        { alive: "alive", moved: "MOVED", gone: "GONE" }.fetch(liveness.status)
      end

      def drift_cell(drift)
        { current: "current", behind: "behind", unpinned: "unpinned",
          never_synced: "never-synced", unknown: "—", multi: "multi-repo",
          frozen: "frozen", local: "local" }.fetch(drift)
      end

      # :unchecked renders as NOTHING — "license: unchecked" reads like a
      # problem when it only means "no machine-checkable license artifact
      # upstream" (non-github, or a repo without a top-level license file).
      # The verdict still lands in the ledger; the row just doesn't speak
      # (owner rule, conventions §10: suppress zero-signal fields).
      def license_cell(license)
        { baseline_recorded: "license: baseline recorded", unchanged: "license: ok",
          changed: "license: CHANGED", unchecked: "" }.fetch(license.status)
      end

      # Trailing context: why an upstream is not alive, or why a license row is
      # flagged. Kept off the aligned columns so the table stays readable.
      def health_detail(row)
        bits = []
        bits << row.liveness.detail if row.liveness.detail && row.liveness.status != :alive
        bits << row.drift_detail if row.drift_detail && %i[behind unpinned].include?(row.drift)
        bits << row.license.detail if row.license.status == :changed
        bits.empty? ? "" : "   #{bits.join(' · ')}"
      end

      def remote_health_summary(report)
        rows = report.rows
        counts = { alive: 0, moved: 0, gone: 0 }
        rows.each { |row| counts[row.liveness.status] += 1 }
        behind = rows.count { |row| row.drift == :behind }
        parts = [pluralize(rows.size, "source"), "#{counts[:alive]} alive"]
        parts << "#{counts[:moved]} moved" if counts[:moved].positive?
        parts << "#{counts[:gone]} gone" if counts[:gone].positive?
        parts << "#{behind} behind" if behind.positive?
        parts.join(", ")
      end

      def remote_health_failure(report)
        gone = report.rows.count { |row| row.liveness.status == :gone }
        "health: #{pluralize(gone, 'upstream')} gone — see the table above"
      end

      # -- mcp entrypoint plumbing (P8-2) ----------------------------------

      # The enabled-slug set nabu_status defaults to (P44-r3b). READ-ONLY: unlike
      # the CLI's effective_profile, the MCP server never WRITES a migration
      # (serving is not the moment to touch config). It mirrors the same three
      # cases in memory: a present config governs; an absent config on a built
      # box uses the catalog's synced sources (no visibility loss); a fresh box
      # falls to the quickstart default. nil is never returned — an explicit set
      # (possibly empty) so the tool filters honestly.
      def mcp_enabled_slugs(config, registry)
        if Nabu::Profile.exist?(config.profile_path)
          return Nabu::Focus.resolve(Nabu::Profile.load(config.profile_path), registry).slugs
        end

        present = mcp_catalog_slugs(config) & registry.slugs
        present.empty? ? Nabu::Profile.default_entries(registry) : present
      end

      # The catalog's source slugs, read-only, for the MCP enablement fallback —
      # [] when there is no catalog yet.
      def mcp_catalog_slugs(config)
        return [] unless File.exist?(config.catalog_path)

        db = Nabu::Store.connect(config.catalog_path, readonly: true)
        db.table_exists?(:sources) ? db[:sources].select_map(:slug) : []
      ensure
        db&.disconnect
      end

      # The diagnostics sink for `nabu mcp`: stderr by default, or a file opened
      # for append (line-buffered) when --log FILE is given. NEVER stdout —
      # stdout is the JSON-RPC protocol channel.
      def mcp_log(path)
        return $stderr if path.to_s.strip.empty?

        # No block form: the log must stay open for the whole server lifetime;
        # `mcp` closes it in its ensure.
        file = File.open(path, "a") # rubocop:disable Style/FileOpen
        file.sync = true
        file
      end

      # SIGINT/SIGTERM → clean shutdown with EOF semantics: exit 0, unwinding the
      # command's ensure (which closes the log). A client that stops the server
      # by closing our stdin gets the same path via the run loop reaching EOF.
      def install_mcp_signal_traps
        %w[INT TERM].each { |signal| trap(signal) { exit(0) } }
      end
    end
  end
end
