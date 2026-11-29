# frozen_string_literal: true

require "time"

require_relative "../errors"
require_relative "../duration_format"
require_relative "../process_probe"
require_relative "run_cards"
require_relative "run_admission"
require_relative "detached_spawn"
require_relative "trickle"

module Nabu
  module Ops
    # The LONG-RUN CONTROL SURFACE (architecture §19/§20) behind `nabu runs
    # start|stop` and the rake trickle aliases: ONE detached runner for the
    # runs that outlive a session, each spawned through Ops::DetachedSpawn
    # and tracked by its run card.
    #
    # Kinds it starts:
    #
    #   crawl  the trickle (Ops::Trickle) — its checks, pidfile, log, stop
    #          flag and messages unchanged under local/trickle/; its child
    #          writes its own crawl card, and on ending with added payloads
    #          a QUEUED load card for the source (never the load itself)
    #   load   load what one source has fetched: `nabu sync SLUG
    #          --parse-only`, then — when the source's index policy is
    #          deferred — `nabu index refresh SLUG`, in one detached child
    #          (LoadRun) whose card, log (beside the card) and price are
    #          written at start
    #
    # A queued card starts by its id (`nabu runs start ID`); `nabu runs stop
    # ID` stops a live run (crawl: the trickle's stop flag; load: SIGINT to
    # the child's process group, the sync's own interrupt path), cancels a
    # queued card, and closes a card that reads died.
    #
    # Owner-started only: the starter predicate (LongRuns.may_start?) is the
    # one place the rule lives. The rake trickle aliases keep their own
    # behaviour and never ask it.
    module LongRuns
      class Refused < Nabu::Error; end

      # The kinds `nabu runs start` starts.
      STARTABLE = %w[crawl load].freeze
      # The refusal line for a starter the rule does not admit.
      OWNER_ONLY = "long runs are started by the owner"
      BIN = File.join(DetachedSpawn::ROOT, "bin", "nabu")
      LOAD_SCRIPT = "require 'nabu'; require 'nabu/ops/long_runs'; " \
                    "Nabu::Ops::LongRuns.load_main(ARGV.fetch(0), ARGV.fetch(1))"
      # const: seconds `runs stop` waits for a load child to exit before reporting it still stopping
      STOP_WAIT = 30

      # May +started_by+ (RunCards.started_by) start a long run? The ONE
      # predicate: a later ruling relaxes it here.
      def self.may_start?(started_by) = started_by == "owner"

      # The run-card gateway over +local_dir+.
      def self.cards(local_dir) = RunCards.new(dir: RunCards.dir(local_dir))

      Price = Data.define(:seconds, :note) do
        def priced? = !seconds.nil?
        def render = priced? ? "~#{Nabu::Eta.format_seconds(seconds)} (#{note})" : note
      end

      # A load's price, read from the stage-timings ledger by the readers
      # the sync and refresh forecasts already use: the source's latest
      # parse+load (Eta.for, kind sync, stage load) plus its latest index
      # stages (IndexPreflight.plan — the stages an inline sync or the
      # deferred refresh runs). No load row = unpriced, said plainly. A
      # forecast fts shadow build is the refresh's own preflight's to price.
      def self.load_price(ledger, slug:)
        load = Nabu::Eta.for(ledger, kind: "sync", scope: slug, stage: "load")
        return Price.new(seconds: nil, note: "unpriced — the ledger holds no load timing for #{slug}") unless load.real?

        plan = Nabu::IndexPreflight.plan(ledger, slug: slug)
        index = plan.total.to_f
        note = "ledger: load #{load.render}"
        note += " + index ~#{Nabu::Eta.format_seconds(index)} (#{plan.stages.size} stage(s))" if index.positive?
        Price.new(seconds: load.seconds + index, note: note)
      end

      # The detached load child's entry (spawned by Control through
      # DetachedSpawn): a new session, the queued card taken as this run
      # (a card that cannot be taken — cancelled, started twice — refuses
      # the run), INT/TERM turned into the stop.
      def self.load_main(slug, card_id)
        Process.setsid
        $stdout.sync = true
        $stderr.sync = true
        config = Nabu::Config.load
        entry = Nabu::SourceRegistry.load(config.sources_path)[slug] or raise Refused, "unknown source: #{slug}"
        card = RunCards::Recorder.new(cards: cards(config.local_dir),
                                      warn: ->(line) { warn("#{Time.now.utc.iso8601} #{line}") })
        raise Refused, "run card #{card_id} could not be taken (no longer queued?)" unless
          card.adopt!(card_id, pid: Process.pid)

        run = LoadRun.new(slug: slug, deferred: entry.index_deferred?, card: card)
        %w[TERM INT].each { |signal| trap(signal) { run.request_stop! } }
        exit(run.run!)
      rescue Refused => e
        warn("#{Time.now.utc.iso8601} REFUSED load #{slug}: #{e.message}")
        exit 1
      end

      # The load child's body, testable in-process: each step a `bin/nabu`
      # subprocess streamed into the log (Shell.stream), the card beaten on
      # every line, finished with one result line. A stop request ends the
      # run at the next step boundary; the group SIGINT a `runs stop` sends
      # interrupts the step in flight, which then reads stopped.
      class LoadRun
        include Nabu::DurationFormat

        MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

        def initialize(slug:, deferred:, card:, out: $stdout, streamer: Nabu::Shell.method(:stream),
                       clock: MONOTONIC, now: -> { Time.now.utc })
          @slug = slug
          @deferred = deferred
          @card = card
          @out = out
          @streamer = streamer
          @clock = clock
          @now = now
          @stop = false
        end

        def request_stop! = @stop = true

        # [label, argv] per step. --accept-long: the owner's start of a
        # long run is the acceptance the inline-budget gate asks for; every
        # other preflight refusal (a deadline that cannot cover a forecast
        # shadow) still stands and ends the run with its own line.
        def steps
          sync = ["sync --parse-only", [BIN, "sync", @slug, "--parse-only", "--accept-long"]]
          refresh = ["index refresh", [BIN, "index", "refresh", @slug, "--accept-long"]]
          @deferred ? [sync, refresh] : [sync]
        end

        # The exit status: 0 done, 130 stopped, the failing step's otherwise.
        def run!
          started = @clock.call
          state, exit_status, detail = drive
          elapsed = format_duration(@clock.call - started)
          result = "load #{@slug} #{detail} (#{elapsed})"
          line("END #{result}")
          @card.finish!(state: state, exit_status: exit_status, result: result)
          exit_status
        end

        private

        def drive
          steps.each do |label, argv|
            return ["stopped", 130, "stopped on request before #{label}"] if @stop

            outcome = step(label, argv)
            return outcome if outcome
          end
          ["finished", 0, "done: #{steps.map(&:first).join(' + ')}#{" — last: #{@last}" if @last}"]
        end

        # nil when the step succeeded; the run's [state, exit, detail] otherwise.
        def step(label, argv)
          line("STEP #{label}: #{argv.drop(1).join(' ')}")
          @last = nil
          @streamer.call(*argv) do |text|
            @out.print("  #{text}")
            @last = text.strip unless text.strip.empty?
            @card.beat!
          end
          line("DONE #{label}")
          nil
        rescue Nabu::Shell::Error => e
          return ["stopped", 130, "stopped on request during #{label}"] if @stop

          ["finished", e.status || 1,
           "failed at #{label} (exit #{e.status || '?'}): #{@last || e.message.lines.first&.chomp}"]
        end

        def line(text) = @out.puts("#{@now.call.utc.iso8601} #{text}")
      end

      # The control surface: `nabu runs start|stop` and the trickle aliases.
      class Control
        include Nabu::DurationFormat

        # +ledger+: a callable returning a read-only ledger handle (or nil);
        # the caller disconnects nothing — Control does. +trickle+: slug →
        # Trickle::Control (the crawl kind's own start/stop, messages and all).
        def initialize(config:, registry:, cards:, out: $stdout, started_by: RunCards.started_by,
                       spawner: DetachedSpawn.method(:spawn), alive: ProcessProbe.method(:alive?),
                       sleeper: ->(seconds) { sleep(seconds) }, signal: ->(sig, pid) { Process.kill(sig, -pid) },
                       ledger: nil, trickle: nil)
          @config = config
          @registry = registry
          @cards = cards
          @out = out
          @started_by = started_by
          @spawner = spawner
          @alive = alive
          @sleeper = sleeper
          @signal = signal
          @ledger = ledger || -> { default_ledger }
          @trickle = trickle || ->(slug) { default_trickle(slug) }
        end

        # `nabu runs start KIND SCOPE`: the owner-only rule, then the kind's start.
        def start!(kind:, scope:)
          refuse_starter!
          raise Refused, "#{kind} is not a kind this runner starts (#{STARTABLE.join(', ')})" unless
            STARTABLE.include?(kind)

          entry = @registry[scope] or raise Refused, "unknown source: #{scope}"
          kind == "crawl" ? start_crawl(entry) : start_load(entry)
        end

        # `nabu runs start ID`: a queued card starts as its own run.
        def start_card!(card)
          refuse_starter!
          raise Refused, "run card #{card.id} is #{card.state}, not queued — only a queued card starts by id" unless
            card.queued?
          raise Refused, "a queued #{card.kind} card is not one this runner starts" unless card.kind == "load"

          entry = @registry[card.scope] or raise Refused, "unknown source: #{card.scope}"
          start_load(entry, card_id: card.id)
        end

        # The crawl kind (and `rake trickle:start`): the trickle's own start.
        def start_crawl(entry)
          adapter = entry.build_adapter
          canonical = File.join(@config.canonical_dir, entry.slug)
          engines = adapter.respond_to?(:paced_crawls) ? adapter.paced_crawls(canonical) : {}
          @trickle.call(entry.slug).start!(engines: engines)
        rescue Trickle::Refused => e
          raise Refused, e.message
        end

        # The crawl stop by slug (`rake trickle:stop`, and `runs stop` of a
        # crawl card): the source's live crawl card reads stopping, then the
        # trickle's own stop — its flag, its wait, its messages. A trickle
        # started before run cards has no card; it stops the same way.
        def stop_crawl(slug, wait: Trickle::Control::DEFAULT_STOP_WAIT)
          @cards.live.select { |card| card.kind == "crawl" && card.scope == slug && card.state != "stopping" }
                     .each { |card| @cards.stopping!(card.id) }
          @trickle.call(slug).stop!(wait: wait)
        end

        # `nabu runs stop ID`. +wait+: seconds to wait for the run to exit
        # (nil = the kind's default).
        def stop!(card, wait: nil)
          return cancel(card) if card.queued?
          return close_dead(card) if card.state == "died" && !RunCards::ENDED_STATES.include?(card.recorded_state)

          unless card.live?
            @out.puts("run #{card.id} already ended (#{card.state})")
            return :idle
          end

          case card.kind
          when "crawl" then stop_crawl(card.scope, wait: wait || Trickle::Control::DEFAULT_STOP_WAIT)
          when "load" then stop_load(card, wait || STOP_WAIT)
          else
            raise Refused, "a #{card.kind} run is not one this runner started — stop it where it runs (pid #{card.pid})"
          end
        end

        private

        def refuse_starter!
          raise Refused, OWNER_ONLY unless LongRuns.may_start?(@started_by)
        end

        def start_load(entry, card_id: nil)
          slug = entry.slug
          verdict = RunAdmission.decide(kind: "load", scope: slug, live: @cards.live)
          raise Refused, "the overlap table refuses: #{verdict.reason}" unless verdict.admit?

          price = price_for(slug)
          # A fresh start takes the source's standing queued card when one
          # waits (the start is that follow-up), else queues one to take.
          id = card_id || @cards.queue!(kind: "load", scope: slug, queued_by: "nabu runs start")
          log = @cards.log_path(id)
          @cards.prime!(id, started_by: @started_by, log: log, price_seconds: price.seconds, price_note: price.note)
          pid = @spawner.call(script: LOAD_SCRIPT, args: [slug, id], log: log)
          unless DetachedSpawn.settled?(pid, alive: @alive, sleeper: @sleeper)
            tail = File.file?(log) ? File.readlines(log).last(8).join : ""
            raise Refused, "the load runner for #{slug} (pid #{pid}) exited at once — log tail:\n#{tail}"
          end

          report_load_start(slug, pid, id, price, log, entry.index_deferred?)
          verdict.notes.each { |note| @out.puts("note: #{note}") }
          pid
        end

        def report_load_start(slug, pid, id, price, log, deferred)
          steps = deferred ? "sync --parse-only, then index refresh (index policy deferred)" : "sync --parse-only"
          @out.puts("load #{slug} started (pid #{pid}) — #{steps}; run card #{id}")
          @out.puts("price: #{price.render}")
          @out.puts("log: #{log}")
          @out.puts("stop: bin/nabu runs stop #{id}; watch: bin/nabu runs watch")
        end

        def price_for(slug)
          ledger = @ledger.call
          LongRuns.load_price(ledger, slug: slug)
        ensure
          ledger&.disconnect
        end

        def stop_load(card, wait)
          @cards.stopping!(card.id) unless card.state == "stopping"
          begin
            @signal.call("INT", card.pid)
          rescue Errno::ESRCH
            nil # gone between the read and the signal: the card reads died
          end
          if DetachedSpawn.exited_within?(card.pid, wait, alive: @alive, sleeper: @sleeper)
            result = @cards.find(card.id)&.result || "(no result line — the card reads died)"
            @out.puts("load #{card.scope} stopped (pid #{card.pid}): #{result}")
            return :stopped
          end

          @out.puts("stop requested for load #{card.scope} (pid #{card.pid}) — the step in flight is interrupted; " \
                    "bin/nabu runs show #{card.id} reads it")
          :requested
        end

        def cancel(card)
          @cards.cancel!(card.id, result: "cancelled before it started (nabu runs stop)")
          @out.puts("cancelled the queued #{card.kind} of #{card.scope} (#{card.id})")
          :cancelled
        end

        def close_dead(card)
          @cards.close_dead!(card.id, result: "died — pid #{card.pid} gone without its finish write; closed by " \
                                              "nabu runs stop")
          @out.puts("closed #{card.id}: died (pid #{card.pid} gone without its finish write)")
          :closed
        end

        def default_ledger
          path = @config.history_path
          File.file?(path) ? Nabu::Store.connect(path, readonly: true) : nil
        end

        def default_trickle(slug)
          Trickle::Control.new(paths: Trickle::Paths.for(local_dir: @config.local_dir, slug: slug),
                               canonical_dir: @config.canonical_dir, cards: @cards, out: @out)
        end
      end

      # -- the in-process long commands (index refresh / maintain, embed,
      # lemma-enrich) -----------------------------------------------------------

      # The overlap table's verdict for a long command starting in THIS
      # process, over the live cards: the caller refuses with the verdict's
      # one line when it does not admit.
      def self.admission(kind:, scope:, local_dir:)
        RunAdmission.decide(kind: kind, scope: scope, live: cards(local_dir).live)
      end

      # The refusal line a long command (+label+) prints when the table
      # does not admit it; nil when it does.
      def self.refusal(kind:, scope:, local_dir:, label:)
        verdict = admission(kind: kind, scope: scope, local_dir: local_dir)
        verdict.admit? ? nil : "#{label} refused — #{verdict.reason}"
      end

      # The run card of a long command running in THIS process (its pid,
      # the declared starter, the price it announced), written through the
      # never-fail Recorder. No heartbeat is declared — these commands have
      # no common progress hook — so the card never reads stalled; died
      # and overrun still read. The command ends it with #done! (one
      # result line) or, from its ensure, #close! with the error in flight:
      # an interrupt reads stopped (exit 130), anything else finished with
      # exit 1. Whichever comes first wins; the other is a no-op.
      class CommandCard
        def self.open(kind:, scope:, local_dir:, price_seconds: nil, price_note: nil,
                      warn: ->(line) { Kernel.warn(line) })
          recorder = RunCards::Recorder.new(cards: LongRuns.cards(local_dir), warn: warn)
          recorder.start!(kind: kind, scope: scope, pid: Process.pid, started_by: RunCards.started_by,
                          price_seconds: price_seconds, price_note: price_note)
          new(recorder, "#{kind} of #{scope}")
        end

        def initialize(recorder, subject)
          @recorder = recorder
          @subject = subject
          @ended = false
        end

        def id = @recorder.id

        def done!(result)
          return if @ended

          @ended = true
          @recorder.finish!(state: "finished", exit_status: 0, result: result)
        end

        def close!(error)
          return if @ended

          @ended = true
          if error.is_a?(SignalException)
            @recorder.finish!(state: "stopped", exit_status: 130, result: "#{@subject} interrupted (#{error.class})")
          else
            reason = error&.message.to_s.lines.first&.chomp || "interrupted"
            @recorder.finish!(state: "finished", exit_status: 1, result: "#{@subject} did NOT complete (#{reason})")
          end
        end
      end

      # Live trickles that carry no run card (started before run cards
      # existed): [[slug, pid]] — `nabu runs` names them so they are never
      # invisible; `rake trickle:stop[slug]` stops them as before.
      def self.cardless_trickles(trickle_dir:, live:, alive: ProcessProbe.method(:alive?))
        carded = live.select { |card| card.kind == "crawl" }.map(&:pid)
        Dir.glob(File.join(trickle_dir, "*.pid")).filter_map do |path|
          pid = Trickle.read_pid(path)
          [File.basename(path, ".pid"), pid] if pid && alive.call(pid) && !carded.include?(pid)
        end
      end
    end
  end
end
