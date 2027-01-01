# frozen_string_literal: true

require "English"
require "fileutils"
require "time"

require_relative "../errors"
require_relative "../duration_format"
require_relative "../eta"
require_relative "../fetch_lock"
require_relative "../index_watcher"
require_relative "../paced_crawl"
require_relative "../process_probe"
require_relative "run_cards"
require_relative "run_admission"
require_relative "run_approvals"
require_relative "owner_alarm"
require_relative "detached_spawn"
require_relative "crawl_positions"
require_relative "load_backlog"

module Nabu
  module Ops
    # The TRICKLE RUNNER (architecture §19): an owner-fired standing crawl
    # of one large, slow-paced source, run OUTSIDE phase work and detached
    # from any session. Where `rake crawl:chain` / `rail:step` spend a
    # phase's capped slice allotment, a trickle loops the source's
    # PacedCrawl slices BACK TO BACK, at the engine's own declared pace,
    # until the cone ends, the engine's declared zero-yield budget or an
    # upstream clean stop / outage / whole-site block (an upstream-refusing
    # slice, PacedCrawl.refusing_reason) ends it, a stop is requested, or a fatal
    # error. It is resumable by construction — the engine's ledger and the
    # held payloads are the state; a re-start picks up at the frontier.
    #
    # TRANSIENT UPSTREAM FAILURES do not end it: a slice that raises a
    # FetchError Trickle.transient? classifies (a non-429 HTTP 5xx, or a
    # RedirectFollow "transport error" that is a dropped or stalled wire —
    # the one shared rule the paced lanes read, Nabu::DroppedWire — or a
    # refused connection) waits a backoff (BACKOFF_START doubling to
    # BACKOFF_CAP, back to the start after any request that answers) and
    # resumes the SAME lane: the engine ledgers per request, so the retried
    # slice re-selects from the frontier. MAX_TRANSIENT consecutive failures
    # stop it with the fatal SUMMARY as before; a 429 (the adapters'
    # RateLimited) and every other error stay fatal at once. A stop
    # request interrupts a backoff wait at once. A crawl under an approval
    # in force, with pages remaining, whose failure is a lost network
    # (Trickle.network_lost?) waits the longer RECOVERY_WAITS ladder past
    # MAX_TRANSIENT instead of ending (Runner#recover!).
    #
    # The runner only CRAWLS: it fetches into canonical/<slug>/ through the
    # engine's fetch_one (the adapter's sanctioned fetch arm) and never
    # loads, syncs or touches db/ — loading stays with normal syncs
    # (`bin/nabu sync <slug> --parse-only` while a trickle runs: it holds
    # the source's FetchLock for its whole life, so a fetching sync of the
    # same source fails fast instead of doubling the request rate against
    # upstream's declared pace, while --parse-only never takes that lock). A
    # carded run that ends while its source's unloaded backlog stands (the
    # disk holds more than is loaded, whatever this run added) writes a
    # QUEUED load card
    # for the source; once the runner is done and the FetchLock released,
    # the detached child of an APPROVED crawl (the owner's, or one under a
    # written approval) loads it itself when nothing else writes
    # (Ops::LongRuns::CrawlFollowUp), and otherwise leaves it queued with
    # the reason on the card. A crawl under an approval is held to the
    # approval's hours by its Guard, asked with every stop check.
    #
    # THE CRAWL LIST: a source whose list of ids (a book index, an API
    # census) is fetched by its sync holds none before its first sync. Its
    # adapter declares the optional hook ensure_crawl_census!
    # (PacedCrawl.seeds_census?), and the runner calls it under the
    # FetchLock before the first lane starts (a SEED line says what it
    # fetched; it fetches nothing when the list is held). A run whose every
    # lane then has an EMPTY census ends saying no list is held — never
    # "cone end", and no zero slice is ledgered as the cone's end; a start
    # of a source with no list and no hook is refused before anything is
    # spawned (LongRuns::Control#start_crawl).
    #
    # The loop READS its state; nothing in it is loop-controlled. All of it
    # lives in local/trickle/ (inside the gitignored instance folder,
    # created on demand):
    #
    #   <slug>.pid   the live runner's pid (written at spawn, removed on exit)
    #   <slug>.log   append-only progress: START per lane, a BEAT line every
    #                HEARTBEAT_EVERY requests inside a slice (a slice at a
    #                slow pace is half an hour of requests — never silence),
    #                one SLICE line per slice (+N held, held, remaining) with
    #                the slice report indented under it, a RETRY line per
    #                transient-failure backoff, STOP + SUMMARY when it ends
    #   <slug>.stop  the stop flag (`trickle:stop`), checked before every
    #                request, consumed on exit
    #
    # Beside them the runner keeps a RUN CARD (Ops::RunCards, local/runs/,
    # kind "crawl"): written at start, its heartbeat stamped after answered
    # requests and during pauses (throttled to CARD_HEARTBEAT), finished
    # with the SUMMARY line. The card hook is a RunCards::Recorder, which
    # can never fail the crawl. Control#start! asks the overlap table
    # (Ops::RunAdmission) over the live cards after its own checks.
    module Trickle
      class Refused < Nabu::Error; end

      # The halt reason a stop request answers through the engine's own
      # clean-stop path (Outcome.halt: the id stays selectable, never
      # ledgered) — so a stop never cuts a request in half.
      STOP_REASON = "trickle stop requested"
      # The run's stop reason when every lane's cone is exhausted.
      CONE_END = "cone end — every lane exhausted"
      DIRNAME = "trickle"

      # const: the first transient-failure backoff (seconds), doubling per
      # consecutive failure up to BACKOFF_CAP
      BACKOFF_START = 60
      # const: the backoff ceiling (seconds) — 15 min
      BACKOFF_CAP = 900
      # const: consecutive transient failures that end the run (fatal)
      MAX_TRANSIENT = 10
      # const: a progress BEAT line every this many requests inside a slice
      HEARTBEAT_EVERY = 10
      # const: the run card's heartbeat interval floor (seconds); a lane
      # paced slower than this declares its own delay (and the time one
      # answer takes, Spec#answer_seconds) instead
      CARD_HEARTBEAT = 120
      TRANSIENT_HTTP = /\bHTTP 5\d\d\b/
      RATE_LIMITED = /\bHTTP 429\b/
      # The one wait the runner takes OUTSIDE the shared dropped-wire rule
      # (Nabu::DroppedWire, which reads every timeout, reset, broken pipe
      # and early end): a connection that could not be opened at all — the
      # box offline or asleep, or upstream restarting — is waited out here
      # too, where the shared rule never asks again.
      UNOPENED_TRANSPORT = Regexp.new(
        "transport error for .*(?:#{['refused', 'Failed to open TCP connection'].join('|')})", Regexp::IGNORECASE
      )

      # const: the RECOVERY LADDER (seconds) — the longer waits an APPROVED
      # crawl takes past MAX_TRANSIENT when the failure is a lost network
      # (Trickle.network_lost?): 30 min doubling to 8 h, 15h30m in all,
      # before it gives up
      RECOVERY_WAITS = [1800, 3600, 7200, 14_400, 28_800].freeze
      NETWORK_LOST = Regexp.new(
        "transport error for .*(?:#{['getaddrinfo', 'nodename nor servname', 'Name or service not known',
                                     'Temporary failure in name resolution', 'No address associated with hostname',
                                     'Connection refused', 'Network is unreachable', 'No route to host',
                                     'Host is down'].join('|')})", Regexp::IGNORECASE
      )

      # Is +error+ a lost network — a failed name lookup or a connection
      # that could not be opened (the box offline or asleep)? Never an
      # answer from upstream: an HTTP status, a reset or a timeout mid-way.
      def self.network_lost?(error) = error.is_a?(Nabu::FetchError) && error.message.match?(NETWORK_LOST)

      # Is +error+ a transient upstream failure the runner waits out?
      def self.transient?(error)
        return false unless error.is_a?(Nabu::FetchError)

        message = error.message
        return false if message.match?(RATE_LIMITED)

        message.match?(TRANSIENT_HTTP) || Nabu::PacedCrawl.dropped_wire?(error) || message.match?(UNOPENED_TRANSPORT)
      end

      # One source's state files under local/trickle/.
      Paths = Data.define(:dir, :slug) do
        def self.for(local_dir:, slug:) = new(dir: File.join(local_dir, DIRNAME), slug: slug)

        def pid = File.join(dir, "#{slug}.pid")
        def log = File.join(dir, "#{slug}.log")
        def stop = File.join(dir, "#{slug}.stop")
      end

      # The pid a pidfile names, nil when absent or unreadable.
      def self.read_pid(path)
        text = File.file?(path) ? File.read(path).strip : ""
        text.match?(/\A\d+\z/) ? Integer(text, 10) : nil
      end

      # Every lane must carry a positive declared pace: the runner never
      # chooses a pace of its own, and a zero-delay lane is a hammer.
      def self.check_lanes!(slug, engines)
        raise Refused, "#{slug} has no paced_crawls lanes — a trickle runs paced-crawl sources only" if
          engines.empty?

        engines.each do |lane, engine|
          next if engine.spec.delay.positive?

          raise Refused, "#{slug}/#{lane} declares no pace (delay #{engine.spec.delay}) — a trickle runs only " \
                         "at an engine's declared, positive delay"
        end
      end

      # The detached child's entry (spawned by Control#start! through
      # spawn_runner): a new session, the adapter's lanes built here, the
      # FetchLock held for the run's whole life, TERM/INT turned into the
      # graceful stop.
      #
      # +approval_id+: the written approval the run was started under
      # (Ops::RunApprovals) — its Guard holds the crawl to its hours.
      # After the crawl, its load follow-up (Ops::LongRuns::CrawlFollowUp):
      # an approved crawl that added payloads loads them here, once the
      # FetchLock is released, when nothing else writes.
      #
      # +starter+: who started the crawl (owner / loop), handed by the
      # spawn — the child has no terminal, so it never asks; its card and
      # its load follow-up carry this starter. Absent (a spawn that named
      # none) = the loop.
      #
      # A crawl the loop started WITHOUT asking (the ask rule let it
      # through) is handed its limit in the approval's place
      # ("limit:SECONDS", TRANSIENT) and its price (+price_seconds+,
      # +price_note+): a transient guard holds it to that limit — the same
      # clean stop between requests a request's hours give, writing
      # nothing and ringing no alarm — and its run card records the price.
      def self.child_main(slug, approval_id = nil, starter = nil, price_seconds = nil, price_note = nil)
        Process.setsid # no controlling terminal: closing the starter's session sends nothing here
        $stdout.sync = true
        $stderr.sync = true
        approval_id = nil if approval_id.to_s.empty?
        limit = transient_seconds(approval_id)
        approval_id = nil if limit
        started_by = child_starter(starter)
        config = Nabu::Config.load
        entry = Nabu::SourceRegistry.load(config.sources_path)[slug] or raise Refused, "unknown source: #{slug}"
        progress = ->(line) { $stdout.print("  #{line}") }
        adapter = entry.build_adapter
        workdir = File.join(config.canonical_dir, slug)
        engines = adapter.paced_crawls(workdir, progress: progress)
        paths = Paths.for(local_dir: config.local_dir, slug: slug)
        cards = RunCards.new(dir: RunCards.dir(config.local_dir))
        # The card's one warning line goes to stderr — appended to the log.
        card = RunCards::Recorder.new(cards: cards, warn: ->(line) { warn("#{Time.now.utc.iso8601} #{line}") })
        approved = { approval_id: approval_id, started_by: started_by }
        guards = if limit
                   transient_guard_factory(limit)
                 elsif approval_id
                   guard_factory(config, approval_id, paths.log)
                 end
        runner = Runner.new(slug: slug, engines: engines, paths: paths, card: card, **approved,
                            alarm: OwnerAlarm.for(config.local_dir), guard_factory: guards,
                            price_seconds: Float(price_seconds.to_s, exception: false),
                            price_note: price_note.to_s.empty? ? nil : price_note,
                            positions: CrawlPositions.new(dir: paths.dir), loads: tracker(config, slug, engines, paths),
                            loader: lambda { |card_id:, unloaded:|
                              follow_up_load(config, cards, entry, approved, card_id, unloaded, signals: [])
                            },
                            pricer: load_pricer(config, slug), seed: PacedCrawl.census_seed(adapter, workdir, progress))
        %w[TERM INT].each { |signal| trap(signal) { runner.request_stop! } }
        hold = lambda do |&run|
          FetchLock.hold(canonical_dir: config.canonical_dir, slug: slug) { run.call }
        end
        crawl_then_load(runner, hold: hold,
                                follow_up: ->(summary) { follow_up(config, cards, entry, approved, summary) })
      rescue FetchLock::AlreadyHeld, Refused => e
        warn("#{Time.now.utc.iso8601} REFUSED #{slug}: #{e.message}")
        File.delete(paths.pid) if paths && Trickle.read_pid(paths.pid) == Process.pid
        exit 1
      end

      # The crawl, under +hold+ (the fetch lock: hold.call { … }), then its
      # load follow-up (+follow_up+: summary → …) once the lock is
      # released. The run answers every Nabu::Error itself; any other
      # exception still ends it with its SUMMARY (Runner#run!'s ensure),
      # and the load of what it fetched follows all the same before the
      # exception goes on to the log. A run that never began (the lock
      # held elsewhere) has no summary and loads nothing. Returns the
      # summary.
      def self.crawl_then_load(runner, hold:, follow_up:)
        finished = false
        summary = hold.call { runner.run! }
        finished = true
        follow_up.call(summary)
        summary
      ensure
        follow_up.call(runner.summary) if !finished && runner.summary
      end

      # The approval argument of a crawl the loop started without asking:
      # "limit:SECONDS" (LongRuns hands it the same way to its children).
      TRANSIENT = "limit:"

      # The seconds of a transient limit argument; nil for a request's id
      # or none.
      def self.transient_seconds(approval_id)
        text = approval_id.to_s
        return nil unless text.start_with?(TRANSIENT)

        Float(text.delete_prefix(TRANSIENT), exception: false)
      end

      # Run id → the transient guard over +seconds+ (RunApprovals::Guard
      # .transient: the hours stop only, over no card).
      def self.transient_guard_factory(seconds, clock: RunApprovals::MONOTONIC)
        lambda do |_run_id|
          RunApprovals::Guard.transient(
            allotted: RunApprovals::Budget.new(seconds: seconds, passages: nil, bytes: nil), clock: clock
          )
        end
      end

      def self.guard_factory(config, approval_id, log)
        approvals = RunApprovals.new(dir: RunApprovals.dir(config.local_dir))
        lambda do |run_id|
          RunApprovals::Guard.begin!(approvals: approvals, approval_id: approval_id, run_id: run_id, pid: Process.pid,
                                     log: log)
        end
      end

      def self.follow_up(config, cards, entry, approved, summary)
        follow_up_load(config, cards, entry, approved, summary.load_card, summary.unloaded || summary.added)
      end

      # The crawl's own load of +card_id+ under the approval rule
      # (LongRuns::CrawlFollowUp), with the crawl's starter and approval
      # (+approved+: approval_id:, started_by:). +signals+: [] while the
      # crawl still runs (a periodic load) — its TERM/INT stay the crawl's
      # graceful stop.
      def self.follow_up_load(config, cards, entry, approved, card_id, added, signals: %w[TERM INT])
        require_relative "long_runs"
        LongRuns::CrawlFollowUp.new(cards: cards, slug: entry.slug, deferred: entry.index_deferred?,
                                    started_by: approved[:started_by], approval_id: approved[:approval_id],
                                    out: $stdout,
                                    ledger: ledger_reader(config), added: added, signals: signals,
                                    index_forecast: lambda { |count|
                                      LongRuns.index_forecast(config, slug: entry.slug, added: count)
                                    }).run!(card_id)
      end

      # The periodic load's pricer (Runner +pricer+): unloaded → the load's
      # scaled price, read through short read-only handles.
      def self.load_pricer(config, slug)
        require_relative "long_runs"
        lambda do |unloaded|
          ledger = ledger_reader(config).call
          index = LongRuns.index_forecast(config, slug: slug, added: unloaded)
          LongRuns.load_price(ledger, slug: slug, added: unloaded, index: index)
        ensure
          ledger&.disconnect
        end
      end

      # The run ledger, read-only (nil on a box that has none).
      def self.ledger_reader(config) = LoadBacklog.ledger(config.history_path)

      # The source's backlog tracker: the held history the trickle log and
      # the crawl ledger's last slices already record, the last load read
      # fresh from the run ledger at every measure.
      def self.tracker(config, slug, engines, paths)
        last_load = LoadBacklog.last_load_reader(ledger_reader(config))
        slices = engines.values.map(&:last_slice)
        LoadBacklog::Tracker.new(marks: LoadBacklog.marks_from_log(paths.log) + LoadBacklog.marks_from_slices(slices),
                                 last_load: -> { last_load.call(slug) })
      end
      private_class_method :guard_factory, :follow_up, :follow_up_load, :ledger_reader, :tracker, :load_pricer

      # Detach the runner through the one long-run spawn (Ops::DetachedSpawn:
      # a fresh ruby, its output appended to the log; setsid keeps the pid,
      # so the pidfile is right from the first instant).
      # +started_by+ rides as the third argument (the approval's place an
      # empty string when there is none).
      # A loop start made without asking rides its price after the
      # starter (+price_seconds+, +price_note+), for the child's card.
      def self.spawn_runner(slug:, log:, approval: nil, started_by: nil, price_seconds: nil, price_note: nil)
        script = "require 'nabu'; require 'nabu/ops/trickle'; Nabu::Ops::Trickle.child_main(*ARGV)"
        args = spawn_args(slug: slug, approval: approval, started_by: started_by, price_seconds: price_seconds,
                          price_note: price_note)
        DetachedSpawn.spawn(script: script, args: args, log: log)
      end

      # The child's argument list: slug, approval (or transient limit),
      # starter, then the price when there is one.
      def self.spawn_args(slug:, approval:, started_by:, price_seconds: nil, price_note: nil)
        return [slug, approval].compact unless started_by
        return [slug, approval.to_s, started_by] if price_seconds.nil?

        [slug, approval.to_s, started_by, price_seconds.to_f.to_s, price_note.to_s]
      end

      # The crawl child's starter as its spawn handed it: owner or loop; a
      # missing or unknown one is the loop (never raised to the owner).
      def self.child_starter(value) = value.to_s == "owner" ? "owner" : "loop"

      # The in-process loop body: everything the daemon does, minus the
      # detach (testable against a real engine over fake lambdas).
      class Runner
        include Nabu::DurationFormat

        # +load_card+: the QUEUED load card the run wrote (nil = none).
        # +unloaded+: the source's unloaded backlog at the end
        # (LoadBacklog; nil = unmeasured).
        Summary = Data.define(:slug, :slices, :added, :held, :remaining, :stop_reason, :elapsed, :load_card,
                              :unloaded) do
          def initialize(unloaded: nil, **rest) = super
        end

        MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        NOW = -> { Time.now.utc }
        SLEEP = ->(seconds) { sleep(seconds) }
        # The lane-opening pause sleeps in steps this long, checking the
        # stop flag between them.
        PAUSE_STEP = 1.0

        # +card+: a RunCards::Recorder (nil = no run card — the in-process
        # tests that do not look at one). +guard_factory+: run id → a
        # RunApprovals::Guard (begun under the approval +approval_id+;
        # raises RunApprovals::Refused when the approval admits no run) —
        # asked with every stop check, so a reached limit stops the crawl
        # the way a stop request does, between requests.
        # +positions+: the box's crawl-position marks (Ops::CrawlPositions)
        # — the run's end records where it stopped (nil = not recorded).
        # +loads+: the source's unloaded-backlog tracker
        # (LoadBacklog::Tracker) — marked with the held count at every
        # lane start, slice and end; the end queues the load whenever the
        # backlog is positive (nil = the run's own yield decides, as
        # before). +loader+: the crawl's own load of its queued card
        # (card_id:, unloaded: → the follow-up's outcome symbol), run
        # between slices when the lane's declared periodic load
        # (PacedCrawl::LoadRule) is due — the crawl fetches nothing while it
        # runs (nil = load at the end only). +pricer+: unloaded → the load's
        # SCALED price (LongRuns::Price, from LongRuns.load_price) read
        # before a periodic load starts (periodic_refusal; nil = unpriced
        # loads run as before).
        # +seed+: the adapter's crawl-list hook (ensure_crawl_census!,
        # bound to the workdir) → a note when it fetched, nil when the list
        # was held; raises a Nabu::Error when it cannot fetch (nil = the
        # adapter declares none).
        # +started_by+: the starter its card records (nil = who is calling,
        # RunCards.started_by — the in-process tests; the detached child
        # always names it). +alarm+: the owner's alarm (Ops::OwnerAlarm —
        # #ring! → one line), rung once when an approved crawl stops for
        # good with pages left (nil = none).
        def initialize(slug:, engines:, paths:, pid: Process.pid, now: NOW, clock: MONOTONIC, sleeper: SLEEP,
                       card: nil, approval_id: nil, guard_factory: nil, positions: nil, loads: nil, loader: nil,
                       pricer: nil, seed: nil, started_by: nil, alarm: nil, price_seconds: nil, price_note: nil)
          Trickle.check_lanes!(slug, engines)
          @slug = slug
          @price_seconds = price_seconds
          @price_note = price_note
          @started_by = started_by
          @alarm = alarm
          @seed = seed
          @paths = paths
          @positions = positions
          @loads = loads
          @loader = loader
          @pricer = pricer
          @pid = pid
          @card = card
          @approval_id = approval_id
          @guard_factory = guard_factory
          @guard = nil
          @card_heartbeat = [CARD_HEARTBEAT, *engines.values.map { |engine| engine.spec.item_seconds.ceil }].max
          @now = now
          @clock = clock
          @sleeper = sleeper
          @stop = false
          # Every request goes through the stop check: a requested stop
          # answers the engine's clean stop instead of the next request.
          @engines = engines.to_h do |lane, engine|
            fetch = ->(id, original) { stop_requested? ? stop_outcome : ask(lane, id, original) }
            [lane, engine.rewire(fetch_one: fetch)]
          end
        end

        # The signal path's stop (TERM/INT in the daemon): same effect as
        # the flag file.
        def request_stop! = @stop = true

        # The run's Summary once its end is written (nil before) — also
        # after an unexpected exception (Trickle.crawl_then_load).
        attr_reader :summary

        def stop_requested? = @stop || File.exist?(@paths.stop) || !@guard&.check.nil?

        # The stop's reason: a reached approval limit says which, else the
        # request.
        def stop_note = @guard&.reason || "stop requested"

        def run!
          started = @clock.call
          open_log!
          File.write(@paths.pid, "#{@pid}\n")
          @card&.start!(kind: "crawl", scope: @slug, pid: @pid, log: @paths.log,
                        started_by: @started_by || RunCards.started_by,
                        heartbeat_every: @card_heartbeat, approval: @approval_id,
                        price_seconds: @price_seconds, price_note: @price_note)
          @slices = 0
          @state = {}
          finished = false
          reason = begin
            @guard = @guard_factory&.call(@card&.id || "crawl-#{@slug}-#{@pid}")
            unasked_line! if @guard&.transient?
            drive
          rescue RunApprovals::Refused => e
            "refused under approval #{@approval_id}: #{e.message}"
          rescue Nabu::Error => e
            "fatal: #{e.class}: #{e.message}"
          end
          summary = finish!(reason, started)
          finished = true
          summary
        ensure
          # An unexpected exception still leaves its SUMMARY line (and then
          # propagates — its backtrace lands in the log via stderr).
          finish!("fatal (unexpected): #{$ERROR_INFO.class}: #{$ERROR_INFO.message}", started) if
            !finished && @log
        end

        private

        def stop_outcome = PacedCrawl::Outcome.halt(reason: STOP_REASON)

        # The log's record of a start the loop made without asking: its
        # price and the limit its transient guard stops it at.
        def unasked_line!
          price = @price_seconds ? "priced ~#{Nabu::Eta.format_seconds(@price_seconds)} (#{@price_note})" : "unpriced"
          line("UNASKED #{@slug}: started by the loop without asking — #{price}; stopped cleanly at its limit, " \
               "#{Nabu::Eta.format_seconds(@guard.allotted.seconds)}")
        end

        # One request through the adapter's fetch_one: an answer (any
        # Outcome) resets the transient-failure streak, and every
        # HEARTBEAT_EVERY-th request of a slice writes a BEAT line. Held
        # and remaining are counted from the slice's starting state and
        # this slice's answers (an ok lands a payload; a refusal is
        # ledgered) — no mid-slice scan of the engine's state.
        def ask(lane, id, original)
          outcome = original.call(id)
          @failures = 0
          note!(nil) if @noted # upstream answers again: the card waits on nothing
          beat(lane, outcome)
          @card&.beat!
          outcome
        end

        def beat(lane, outcome)
          @beat ||= { requests: 0, ok: 0, settled: 0 }
          @beat[:requests] += 1
          @beat[:ok] += 1 if outcome.ok?
          @beat[:settled] += 1 if outcome.ok? || %i[denied empty].include?(outcome.status)
          return unless (@beat[:requests] % HEARTBEAT_EVERY).zero?

          held, remaining = @state.fetch(lane)
          line("BEAT #{@slug}/#{lane} ##{@slices + 1}: #{@beat[:requests]} request(s) this slice, " \
               "#{format('%+d', @beat[:ok])} held this slice, held #{held + @beat[:ok]}, " \
               "remaining #{[remaining - @beat[:settled], 0].max}")
        end

        def open_log!
          FileUtils.mkdir_p(@paths.dir)
          @log = File.open(@paths.log, "a")
          @log.sync = true
        end

        def line(text) = @log.puts("#{@now.call.utc.iso8601} #{text}")

        # The stop reason: the crawl list made sure of, then every lane in
        # turn, slices back to back.
        def drive
          reason = ensure_list
          return reason if reason

          @engines.each do |lane, engine|
            start_lane(lane, engine)
            reason = drive_lane(lane, engine)
            return reason if reason
          end
          CONE_END
        end

        # nil when there is a list to crawl; the stop reason otherwise.
        def ensure_list
          begin
            note = @seed&.call
          rescue Nabu::Error => e
            return "no crawl list: fetching it failed — #{e.message}"
          end
          line("SEED #{@slug}: #{note}") if note
          return nil unless @engines.values.all?(&:universe_empty?)

          "no crawl list held — every lane's census is empty, nothing to crawl " \
            "(#{@seed ? 'the fetched list names no id' : 'its sync fetches the list'})"
        end

        def start_lane(lane, engine)
          diagnosis = engine.diagnose
          @state[lane] = [diagnosis.held_count, diagnosis.remaining_count]
          @start_held ||= {}
          @start_held[lane] = diagnosis.held_count
          line("START #{@slug}/#{lane} (pid #{@pid}): held #{diagnosis.held_count}, remaining " \
               "#{diagnosis.remaining_count} — delay #{engine.spec.delay}s/request, slice #{engine.spec.slice}")
          mark_held!
          # One pace interval before the lane's first request: the engine
          # paces between its own requests, but not against the last
          # request of a previous run, lane or sync.
          pause(engine.spec.delay)
        end

        # nil when the lane's cone is done; the stop reason otherwise.
        def drive_lane(lane, engine)
          zero_streak = 0
          budget = engine.spec.schedule.stop_after_zero_slices
          loop do
            return stop_note if stop_requested?

            @beat = nil
            report = slice_or_wait(lane, engine)
            next if report.nil?

            record_slice(lane, report)
            return nil if report.classification == :cone_exhausted

            reason = stop_reason(report)
            return reason if reason

            zero_streak = report.zero_yield? ? zero_streak + 1 : 0
            if zero_streak >= budget
              return "#{zero_streak} consecutive zero-yield slice(s) — the declared budget " \
                     "(stop_after_zero_slices: #{budget}); read the last slice report before restarting"
            end

            periodic_load!(engine.spec.schedule.periodic_load)
          end
        end

        # Between slices of a crawl that goes on: when the lane's declared
        # periodic load is due (LoadRule#due? over the backlog), queue the
        # load and run it here — fetching paused, the crawl card still
        # beating — then continue. A stop asked during the load takes
        # effect after it, at the next stop check.
        def periodic_load!(rule)
          return if rule.nil? || @loads.nil? || @loader.nil? || @card.nil? || stop_requested?

          measure = @loads.measure(held_total)
          now = @now.call.utc
          return unless rule.due?(measure, now: now, last_try: @last_load_try)

          @last_load_try = now
          price = @pricer&.call(measure.unloaded)
          if (reason = periodic_refusal(price))
            line("LOAD-DEFERRED #{@slug}: #{measure.describe} — #{reason}; fetching continues, the backlog loads " \
                 "at the crawl's end")
            return
          end
          id = queue_load!(added_so_far, measure)
          return if id.nil?

          line("LOAD-PAUSE #{@slug}: #{measure.describe} — at least " \
               "#{rule.threshold(measure.baseline)} (the declared periodic load); " \
               "#{"priced #{price.render}; " if price}fetching pauses for it")
          outcome = beating { @loader.call(card_id: id, unloaded: measure.unloaded) }
          line("RESUME #{@slug}: the load returned #{outcome} — fetching continues")
        end

        # Why a due periodic load must not start, or nil. The load pauses
        # the crawl for its whole run, so the rule reads its SCALED price
        # (the parse by the backlog, the index step by the rows it adds —
        # LongRuns.load_price). Never between slices: a load whose index
        # step rebuilds the whole index (the shadow past the rewrite
        # ceiling — an O(corpus) arrival event, the 2026-12-08 wellcome
        # shape); one priced past what the run's approval hours still
        # leave; one that cannot be priced while such a limit stands (it
        # cannot be shown to fit). Without a limit an unpriced load runs:
        # its own steps price their work after the parse (IndexPreflight)
        # and run under the index watcher, which kills only a stalled
        # writer; a load whose index step dies heals itself once
        # (LongRuns::LoadRun).
        def periodic_refusal(price)
          return nil if price.nil?
          return "its index step rebuilds the whole index (#{price.render}) — never a between-slices pause" if
            price.whole_index

          left = @guard&.seconds_left
          return nil if left.nil?
          unless price.priced?
            return "#{price.note} — it cannot be shown to fit the #{format_duration(left)} its approval's hours " \
                   "limit leaves"
          end
          return nil if price.seconds <= left

          "priced #{price.render}, more than the #{format_duration(left)} its approval's hours limit leaves"
        end

        def added_so_far = @state.sum { |lane, (held, _)| held - @start_held.to_h.fetch(lane, held) }

        # The crawl card's heartbeat kept while the block runs (a load is
        # minutes of silence for the crawl).
        def beating
          beater = Thread.new do
            loop do
              sleep(@card_heartbeat)
              @card.beat!
            end
          end
          yield
        ensure
          beater&.kill
        end

        # The slice's Report, or nil after a transient failure's backoff
        # (the caller loops: the stop check first, then the same lane).
        # The MAX_TRANSIENT-th consecutive failure re-raises — fatal.
        def slice_or_wait(lane, engine)
          engine.slice!
        rescue Nabu::FetchError => e
          raise unless Trickle.transient?(e)

          @failures = @failures.to_i + 1
          return recover!(lane, e) if @failures >= MAX_TRANSIENT

          wait = [BACKOFF_START * (2**(@failures - 1)), BACKOFF_CAP].min
          line("RETRY #{@slug}/#{lane}: transient failure #{@failures}/#{MAX_TRANSIENT} (#{e.message}) — " \
               "waiting #{format_duration(wait)}, then resuming the lane")
          note!("retry #{@failures}/#{MAX_TRANSIENT}: waiting #{format_duration(wait)} — #{e.message}")
          pause(wait)
          nil
        end

        # Past MAX_TRANSIENT consecutive failures: a crawl under an approval
        # in force, with pages remaining, whose failure is a lost network
        # (Trickle.network_lost? — the box offline or asleep) climbs the
        # RECOVERY_WAITS ladder one rung per further failure and resumes the
        # lane after each wait; nil after a wait. Anything else — no
        # approval, upstream's own answers (a 5xx), nothing remaining — and
        # the ladder's end, or a next wait longer than the approval's hours
        # leave, re-raises: fatal, as before. A spent or revoked approval
        # ends a wait at once through the stop check (pause), never retried.
        def recover!(lane, error)
          unless recoverable?(lane, error)
            raise error.class, "#{error.message} (#{@failures} consecutive transient failures — giving up)"
          end

          rung = @failures - MAX_TRANSIENT
          wait = RECOVERY_WAITS[rung]
          left = @guard.seconds_left
          if wait && left && left < wait
            short = "the next wait (#{format_duration(wait)}) is longer than the #{format_duration(left)} its " \
                    "approval's hours leave"
          end
          give_up!(lane, error, rung, short) if wait.nil? || short

          line("RECOVER #{@slug}/#{lane}: name lookup or connection failure #{@failures} times running " \
               "(#{error.message}) — waiting #{format_duration(wait)} (recovery wait #{rung + 1}/" \
               "#{RECOVERY_WAITS.size} under approval #{@approval_id}), then resuming the lane")
          note!("recovery wait #{rung + 1}/#{RECOVERY_WAITS.size}: waiting #{format_duration(wait)} after " \
                "#{@failures} failed name lookups or connections (approval #{@approval_id})")
          pause(wait)
          nil
        end

        def recoverable?(lane, error)
          Trickle.network_lost?(error) && !@approval_id.nil? && !@guard.nil? && @guard.check.nil? &&
            @state.fetch(lane, [0, 0]).last.positive?
        end

        # The final stop of a lost network: a GIVE-UP line and the card's
        # note, then the fatal raise (its SUMMARY and the card's result).
        def give_up!(lane, error, waits, reason)
          waited = format_duration(RECOVERY_WAITS.first(waits).sum)
          what = "#{waits} recovery wait#{'s' unless waits == 1}"
          line("GIVE-UP #{@slug}/#{lane}: name lookup or connection failure persists after #{what} (#{waited})" \
               "#{" — #{reason}" if reason} — the crawl stops")
          note!("gave up: name lookup or connection failure persists after #{what} (#{waited})" \
                "#{" — #{reason}" if reason}")
          tail = waits.zero? ? "" : ", then #{what} over #{waited}"
          raise error.class, "#{error.message} (#{MAX_TRANSIENT} consecutive transient failures#{tail} — giving up" \
                             "#{": #{reason}" if reason})"
        end

        # The run card's note: what the crawl waits on (nil clears it).
        def note!(text)
          @noted = !text.nil?
          @card&.note!(text)
        end

        def stop_reason(report)
          return PacedCrawl.refusing_reason(report) if report.classification == :upstream_refusing

          if report.classification == :clean_stop
            return stop_note if report.halt[:reason] == STOP_REASON

            return "clean stop at #{report.halt[:id]}: #{report.halt[:reason]} — upstream asked the crawl to stop"
          end
          return unless report.classification == :outage_abort

          "upstream outage — #{report.outage[:count]} consecutive outage answer(s) at #{report.outage[:ids].first}" \
            "…#{report.outage[:ids].last}; restart once upstream recovers"
        end

        def record_slice(lane, report)
          @slices += 1
          @state[lane] = [report.held[:after], report.remaining[:after]]
          added = report.held[:after] - report.held[:before]
          label = report.classification.to_s.tr("_", "-")
          line("SLICE #{@slug}/#{lane} ##{@slices} [#{label}]: #{format('%+d', added)} held, held " \
               "#{report.held[:after]}, remaining #{report.remaining[:after]} (#{report.attempted} asked, " \
               "#{report.requests} request(s) in #{format_duration(report.elapsed)})")
          report.lines.each { |text| @log.puts("  #{text}") }
          mark_held!
        end

        # The held count over EVERY lane now: a started lane's own state,
        # a lane not started yet its offline diagnosis (taken once — the
        # run does not touch it before it starts). Only with a tracker.
        def held_total
          @engines.sum do |lane, engine|
            next @state[lane].first if @state.key?(lane)

            (@idle_held ||= {})[lane] ||= begin
              engine.diagnose.held_count
            rescue Nabu::Error
              0
            end
          end
        end

        def mark_held! = @loads&.mark!(at: @now.call.utc, held: held_total)

        # Sleeps +seconds+ in PAUSE_STEP steps (counted, not measured — the
        # sleeper is injectable), ending early on a stop request.
        def pause(seconds)
          left = seconds
          while left.positive? && !stop_requested?
            step = [left, PAUSE_STEP].min
            @sleeper.call(step)
            left -= step
            @card&.beat!
          end
        end

        def finish!(reason, started)
          refresh_state!
          record_position!
          held = @state.values.sum(&:first)
          remaining = @state.values.sum(&:last)
          added = @state.sum { |lane, (lane_held, _)| lane_held - @start_held.to_h.fetch(lane, lane_held) }
          elapsed = @clock.call - started
          measure = measure_backlog!
          load_card = queue_load!(added, measure)
          summary = "SUMMARY #{@slug}: #{@slices} slice(s), #{format('%+d', added)} held, held #{held}, remaining " \
                    "#{remaining}, #{format_duration(elapsed)} — #{reason}#{heal_note(load_card)}"
          line("STOP #{@slug}: #{reason}")
          line(summary)
          state = ["stop requested", @guard&.reason].include?(reason) ? "stopped" : "finished"
          # The approval's job is finished only when the crawl reports its
          # cone exhausted (LongRuns.command_finished's crawl row).
          exit_status = reason.start_with?("fatal", "refused") ? 1 : 0
          @guard&.finish!(ending: state, finished: reason == CONE_END ? "the crawl reported its cone exhausted" : nil,
                          exit_status: exit_status, result: summary)
          @card&.finish!(state: state, exit_status: exit_status, result: summary)
          alarm_at_end!(reason, remaining)
          @summary = Summary.new(slug: @slug, slices: @slices, added: added, held: held, remaining: remaining,
                                 stop_reason: reason, elapsed: elapsed, load_card: load_card,
                                 unloaded: measure&.unloaded)
        ensure
          cleanup!
        end

        # A crawl run under a run request (the owner's yes) rings the
        # owner's alarm once at EVERY end — its cone's end, a limit, a stop,
        # a give-up, a fatal error — with its ALARM line in the log; the
        # outcome is on the request (RunApprovals#end_run!). Never for a
        # crawl under no request, nor for a begin its request refused (no
        # run took place).
        def alarm_at_end!(reason, remaining)
          return if @alarm.nil? || @approval_id.nil? || @guard.nil?
          return if reason.start_with?("refused")

          left = remaining.positive? ? "stopped with #{remaining} page(s) left" : "ended with nothing left"
          line("ALARM #{@slug}: #{left} under request #{@approval_id} (#{reason}) — #{@alarm.ring!}")
        end

        # The source's unloaded backlog now (LoadBacklog), marked and
        # logged as a BACKLOG line; nil without a tracker or a readable
        # last load.
        def measure_backlog!
          return nil if @loads.nil?

          mark_held!
          measure = @loads.measure(held_total)
          line(backlog_line(measure)) if measure
          measure
        end

        def backlog_line(measure) = "BACKLOG #{@slug}: held #{measure.held} — #{measure.describe}"

        # The SUMMARY's tail when the crawl queued a load: a load a crawl
        # starts for itself never takes the whole-index pass (it was not
        # priced for one), so its slice can be left held — and nothing
        # heals that by itself. The one command that does, named.
        def heal_note(load_card)
          return "" if load_card.nil?

          " · #{Control::HEAL_NOTE}#{Nabu::IndexWatcher.heal_command(@slug)}"
        end

        # The crawl → load follow-up's card: a carded crawl whose source
        # owes a load — its unloaded backlog positive, whatever this run
        # added and however it ended (without a measure: this run added
        # payloads) — writes a QUEUED load card for its source (one per
        # source — a standing one is reused) and names it in the log;
        # returns its id. The runner itself never loads: after it ends,
        # its process may (child_main's follow-up, LongRuns::CrawlFollowUp).
        def queue_load!(added, measure = nil)
          owed = measure ? measure.positive? : added.positive?
          return if @card.nil? || !owed

          why = "#{format('%+d', added)} held"
          why += "; #{measure.render} since the last load" if measure
          id = @card.queue!(kind: "load", scope: @slug, queued_by: "crawl run #{@card.id}: #{why}")
          line("QUEUED load of #{@slug} (run card #{id}) — start it with: bin/nabu runs start #{id}") if id
          id
        end

        # The summary's numbers from a fresh OFFLINE diagnosis (a fatal
        # error mid-slice leaves the last report behind the disk); the
        # last known state stands for a lane whose diagnosis fails.
        def refresh_state!
          @state.each_key do |lane|
            diagnosis = @engines.fetch(lane).diagnose
            @state[lane] = [diagnosis.held_count, diagnosis.remaining_count]
          rescue Nabu::Error
            next
          end
        end

        # Where the crawl stopped, as this box's newest seen position — so a
        # later start refuses a copy from an earlier point. Never fails the
        # run's end.
        def record_position!
          @positions&.record!(CrawlPositions.read(@slug, @engines))
        rescue SystemCallError, IOError, JSON::GeneratorError => e
          line("POSITION #{@slug}: not recorded (#{e.class}: #{e.message})")
        end

        def cleanup!
          File.delete(@paths.pid) if Trickle.read_pid(@paths.pid) == @pid
          FileUtils.rm_f(@paths.stop)
          @log&.close
          @log = nil
        end
      end

      # The owner-facing control surface behind the three rake tasks.
      class Control
        DEFAULT_STOP_WAIT = 90
        SETTLE = 3
        POLL = 0.5
        HELD_RE = /held (\d+), remaining (\d+)/

        # +cards+: the run-card reader (RunCards) whose live cards the
        # overlap table judges at start; nil = none to judge. +positions+:
        # the box's crawl-position marks (Ops::CrawlPositions) — a start
        # from a position older than one this box has seen is refused.
        def initialize(paths:, canonical_dir:, alive: ProcessProbe.method(:alive?),
                       spawner: Trickle.method(:spawn_runner), out: $stdout, sleeper: ->(seconds) { sleep(seconds) },
                       cards: nil, positions: nil)
          @paths = paths
          @canonical_dir = canonical_dir
          @cards = cards
          @positions = positions
          @alive = alive
          @spawner = spawner
          @out = out
          @sleeper = sleeper
        end

        # The live runner's pid, nil when none runs.
        def running_pid
          pid = Trickle.read_pid(@paths.pid)
          pid && @alive.call(pid) ? pid : nil
        end

        # Refuses (Refused) without lanes, beside a live runner, or while a
        # sync/rail step holds the source's FetchLock; otherwise detaches a
        # runner and returns its pid.
        #
        # +approval+: the id of the written approval the start is made
        # under (the loop's start, Ops::LongRuns) — handed to the child.
        # +started_by+: the starter the child records (owner / loop) —
        # handed to it, since the detached child has no terminal to ask.
        # +price_seconds+/+price_note+: the price of a crawl the loop
        # started without asking (its +approval+ then "limit:SECONDS"),
        # handed on for the child's run card.
        def start!(engines:, settle: SETTLE, approval: nil, started_by: nil, price_seconds: nil, price_note: nil)
          slug = @paths.slug
          Trickle.check_lanes!(slug, engines)
          pid = running_pid
          if pid
            raise Refused,
                  "a trickle of #{slug} is already running (pid #{pid}) — rake \"trickle:stop[#{slug}]\" first"
          end

          probe_fetch_lock!
          admit!
          admit_position!(engines)
          FileUtils.mkdir_p(@paths.dir)
          FileUtils.rm_f(@paths.stop)
          extra = approval ? { approval: approval } : {}
          extra[:started_by] = started_by if started_by
          extra.merge!(price_seconds: price_seconds, price_note: price_note) if price_seconds
          pid = @spawner.call(slug: slug, log: @paths.log, **extra)
          File.write(@paths.pid, "#{pid}\n")
          settle!(pid, settle)
          @out.puts("trickle #{slug} started (pid #{pid}) — #{engines.size} lane(s): #{engines.keys.join(', ')}")
          @out.puts("log: #{@paths.log}")
          @out.puts("stop: bundle exec rake \"trickle:stop[#{slug}]\"; status: bundle exec rake trickle:status")
          pid
        end

        # :idle (nothing ran — stale state cleared), :stopped (the runner
        # exited within +wait+ seconds) or :requested (it is finishing its
        # current request).
        def stop!(wait: DEFAULT_STOP_WAIT)
          slug = @paths.slug
          pid = running_pid
          unless pid
            FileUtils.rm_f(@paths.pid)
            FileUtils.rm_f(@paths.stop)
            last = File.file?(@paths.log) ? Control.tail(@paths, @alive) : nil
            @out.puts("no trickle running for #{slug}#{" — last: #{last}" if last}")
            return :idle
          end

          File.write(@paths.stop, "#{Time.now.utc.iso8601}\n")
          if exited_within?(pid, wait)
            summary = Control.last_line(@paths.log, /SUMMARY/) || "(no SUMMARY)"
            @out.puts("trickle #{slug} stopped (pid #{pid}): #{summary}")
            return :stopped
          end

          @out.puts("stop requested for #{slug} (pid #{pid}) — the runner finishes its current request (at most one " \
                    "pace interval plus the request) and writes its SUMMARY line; rake trickle:status shows it")
          :requested
        end

        # One line per local/trickle/ entry: RUNNING / finished / DIED.
        # +counts+ (slug → [held, remaining], nil when unknowable) is the
        # OFFLINE disk count — the same diagnosis the SUMMARY line takes
        # (Control.disk_counts over the adapter's lanes); a running slice
        # writes its SLICE line only at slice end, so the log's numbers
        # freeze for the whole slice while the disk moves. Without a disk
        # count the newest logged numbers stand, marked "(as logged)".
        def self.status(dir:, out: $stdout, alive: ProcessProbe.method(:alive?), counts: ->(_slug) {})
          slugs = Dir.glob(File.join(dir, "*.{pid,log}")).map { |path| File.basename(path, ".*") }.uniq.sort
          if slugs.empty?
            out.puts("no trickles (#{dir} holds no runner state)")
            return
          end

          slugs.each { |slug| out.puts(status_line(Paths.new(dir: dir, slug: slug), alive, counts)) }
        end

        # [held, remaining] summed over +engines+' offline diagnoses (no
        # request), nil when there are none or one fails.
        def self.disk_counts(engines)
          return nil if engines.nil? || engines.empty?

          diagnoses = engines.values.map(&:diagnose)
          [diagnoses.sum(&:held_count), diagnoses.sum(&:remaining_count)]
        rescue Nabu::Error
          nil
        end

        # A finished crawl states WHY it ended — its SUMMARY's own reason
        # (Runner#finish!) — before the numbers, since a follow-up load's
        # LOAD line pushes the SUMMARY out of "last:".
        def self.status_line(paths, alive, counts = ->(_slug) {})
          pid = Trickle.read_pid(paths.pid)
          summary = last_line(paths.log, /SUMMARY/)
          running = pid && alive.call(pid)
          state = if running then "RUNNING (pid #{pid})"
                  elsif summary || pid.nil? then "finished"
                  else "DIED (pid #{pid} gone, no SUMMARY line)"
                  end
          reason = summary[SUMMARY_REASON_RE, 1] if summary && !running
          held = numbers(paths, counts)
          head = reason ? ["#{state} — stopped: #{reason}", held].compact.join("; ") : [state, held].compact.join(" — ")
          "#{paths.slug}: #{head}; last: #{tail(paths, alive)}"
        end

        # The words before the heal command a SUMMARY names when its crawl
        # queued a load (Runner#heal_note).
        HEAL_NOTE = "its load never starts a whole-index pass; a slice it leaves held heals with: "

        # Runner#finish!'s SUMMARY: the reason is everything after the
        # duration's " — " (a reason may itself hold " — "), up to the
        # heal note when one follows.
        SUMMARY_HEAD = /SUMMARY \S+: \d+ slice\(s\), [+-]?\d+ held, held \d+, remaining \d+, \S+ — /
        HEAL_TAIL = / · #{Regexp.escape(HEAL_NOTE)}.*/
        SUMMARY_REASON_RE = /#{SUMMARY_HEAD}(.+?)(?:#{HEAL_TAIL})?\z/

        # A runner's event lines open with an ISO-8601 UTC stamp (Runner#line).
        STAMP_RE = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z /
        LOAD_RE = /\A\S+ LOAD \S+ \(run card ([^)\s]+)\)/
        # A Ruby traceback head ends in the exception class: "…: message (Class)".
        TRACE_CLASS_RE = /\(([A-Z]\w*(?:::[A-Z]\w*)*)\)\z/

        # What the log last says, read for the owner: the newest STAMPED
        # event line (never a traceback line), then — when that event
        # handed the crawl's fetch to a follow-up load — that load's outcome
        # from its run card (local/runs/, beside local/trickle/), then a
        # plain note when unstamped crash output trails the event (the
        # exception class only). Indented report lines are skipped.
        def self.tail(paths, alive)
          lines = log_lines(paths.log)
          return "(empty log)" if lines.empty?

          index = lines.rindex { |text| text.match?(STAMP_RE) }
          event = index ? lines[index] : "(no stamped event line)"
          crash = lines.drop(index ? index + 1 : 0).reject { |text| text.match?(/\A\s/) || text.empty? }
          card_id = event[LOAD_RE, 1]
          parts = [event]
          parts << load_outcome(paths, card_id, alive) if card_id
          parts << crash_note(crash) unless crash.empty?
          parts.join("; ")
        end

        def self.log_lines(path)
          return [] unless File.file?(path)

          File.read(path, encoding: Encoding::UTF_8).scrub("�").lines(chomp: true)
        end

        def self.load_outcome(paths, card_id, alive)
          cards = RunCards.new(dir: RunCards.dir(File.dirname(paths.dir)), alive: alive)
          card = cards.all.find { |each| each.id == card_id }
          return "its load card #{card_id} is not in #{cards.dir}" if card.nil?

          case card.state
          when "finished" then "load finished, exit #{card.exit_status}"
          when "died" then "load reads died (pid #{card.pid} gone without its finish write)"
          else "load reads #{card.state}"
          end
        end

        def self.crash_note(crash)
          klass = crash.lazy.filter_map { |text| text[TRACE_CLASS_RE, 1] }.first
          "a crash trace follows in the log#{" (#{klass})" if klass}"
        end
        private_class_method :log_lines, :load_outcome, :crash_note

        def self.numbers(paths, counts)
          held, remaining = counts.call(paths.slug)
          return "held #{held}, remaining #{remaining} (on disk)" if held

          logged = last_line(paths.log, HELD_RE)&.match(HELD_RE)
          "held #{logged[1]}, remaining #{logged[2]} (as logged)" if logged
        end
        private_class_method :numbers

        # The log's last line matching +pattern+ (report lines are indented
        # and skipped by an anchored pattern), nil when none.
        def self.last_line(path, pattern)
          return nil unless File.file?(path)

          File.readlines(path, chomp: true).reverse_each.find { |text| text.match?(pattern) && !text.start_with?(" ") }
        end

        private

        # The overlap table over the live run cards, after the pidfile and
        # FetchLock checks (which keep their own messages): a crawl shares
        # the box with everything but another crawl of the same source.
        def admit!
          return if @cards.nil?

          verdict = RunAdmission.decide(kind: "crawl", scope: @paths.slug, live: @cards.live)
          raise Refused, "the overlap table refuses: #{verdict.reason}" unless verdict.admit?
        end

        # The crawl resumes only from the newest position this box has
        # seen (a restored older copy is refused, said in plain words).
        def admit_position!(engines)
          @positions&.admit!(CrawlPositions.read(@paths.slug, engines))
        rescue CrawlPositions::Refused => e
          raise Refused, e.message
        end

        def probe_fetch_lock!
          FetchLock.hold(canonical_dir: @canonical_dir, slug: @paths.slug) { nil }
        rescue FetchLock::AlreadyHeld => e
          raise Refused, "a sync or rail step is fetching #{@paths.slug} (#{e.message}) — let it finish first"
        end

        # A runner that dies at birth (unknown census, a refused lock) is
        # reported with its log tail instead of a false "started".
        def settle!(pid, seconds)
          polls = (seconds / POLL).ceil
          polls.times do
            break unless @alive.call(pid)

            @sleeper.call(POLL)
          end
          return if @alive.call(pid)

          FileUtils.rm_f(@paths.pid) if Trickle.read_pid(@paths.pid) == pid
          tail = File.file?(@paths.log) ? File.readlines(@paths.log).last(8).join : ""
          raise Refused, "the trickle runner for #{@paths.slug} (pid #{pid}) exited at once — log tail:\n#{tail}"
        end

        def exited_within?(pid, seconds)
          polls = (seconds / POLL).ceil
          polls.times do
            return true unless @alive.call(pid)

            @sleeper.call(POLL)
          end
          !@alive.call(pid)
        end
      end
    end
  end
end
