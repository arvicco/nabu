# frozen_string_literal: true

require "English"
require "time"

require_relative "../errors"
require_relative "../duration_format"
require_relative "../process_probe"
require_relative "run_cards"
require_relative "run_admission"
require_relative "run_approvals"
require_relative "detached_spawn"
require_relative "embed_backlog"
require_relative "embed_timings"
require_relative "trickle"

module Nabu
  module Ops
    # The LONG-RUN CONTROL SURFACE (architecture §19/§20) behind `nabu runs
    # start|stop|approve` and the rake trickle aliases: ONE detached runner
    # for the runs that outlive a session, each spawned through
    # Ops::DetachedSpawn and tracked by its run card.
    #
    # Kinds it starts:
    #
    #   crawl     the trickle (Ops::Trickle) — its checks, pidfile, log, stop
    #             flag and messages unchanged under local/trickle/; its child
    #             writes its own crawl card. A crawl that ends having added
    #             payloads loads them itself when it was APPROVED (started
    #             by the owner, or under a written approval) and nothing
    #             else writes (CrawlFollowUp); otherwise it leaves a QUEUED
    #             load card, the reason on it
    #   load      load what one source has fetched: `nabu sync SLUG
    #             --parse-only`, then — when the source's index policy is
    #             deferred — `nabu index refresh SLUG` (LoadRun)
    #   embed     `nabu embed` over the embed-flagged sources (scope corpus)
    #   lemma     `nabu lemma-enrich LANGUAGE` (scope the language)
    #   reuse     `nabu reuse build SCOPE`
    #   maintain  `nabu index maintain` (scope corpus)
    #
    # load and the four command kinds run in one detached child each
    # (StepRun): every step a `bin/nabu` subprocess streamed into the log
    # beside the card — the commands' own start code, unchanged — and each
    # is priced at start from the stage-timings ledger (unpriced said
    # plainly) and asks the overlap table with its own admission kind. A
    # step runs with NABU_RUN_PARENT naming the run's card, so the command
    # inside writes no second card and its own admission ask does not see
    # its run as a rival.
    #
    # WHO MAY START (LongRuns.may_start?): the owner (a command typed at a
    # terminal — RunCards.started_by), always; the loop only under a
    # matching approval in force (Ops::RunApprovals — exactly that kind and
    # scope) that the run as priced and measured at start fits inside. A
    # loop start with none files a numbered REQUEST (its --why and the
    # limits it asks, the price computed now) and does not start. The
    # runner holds a run to the approval's limits (RunApprovals::Guard) and
    # stops it cleanly at one; a restart counts what earlier runs under the
    # approval consumed. Only the owner answers or approves. A detached
    # child never asks who is calling: it inherits its card's starter and
    # approval (the crawl child is handed both by its spawn).
    module LongRuns
      class Refused < Nabu::Error; end
      # The loop's start held no approval and filed (or found) a numbered
      # request instead: the run did not start; the line says which number
      # the owner answers.
      class Requested < Refused; end

      # What the loop asks with a start it holds no approval for: its one
      # line of reason and the limits it asks (RunApprovals::Limits).
      Request = Data.define(:why, :limits)

      # The kinds `nabu runs start` starts.
      STARTABLE = %w[crawl load embed lemma reuse maintain].freeze
      # The kinds whose run is one `bin/nabu` command in a StepRun.
      COMMAND_KINDS = %w[embed lemma reuse maintain].freeze
      # The refusal line's head for a starter the rule does not admit.
      OWNER_ONLY = "long runs are started by the owner"
      BIN = File.join(DetachedSpawn::ROOT, "bin", "nabu")
      LOAD_SCRIPT = "require 'nabu'; require 'nabu/ops/long_runs'; Nabu::Ops::LongRuns.load_main(*ARGV)"
      RUN_SCRIPT = "require 'nabu'; require 'nabu/ops/long_runs'; Nabu::Ops::LongRuns.run_main(*ARGV)"
      # The environment variable a run's step carries: the run's card id.
      PARENT_ENV = "NABU_RUN_PARENT"
      # const: seconds `runs stop` waits for a load child to exit before reporting it still stopping
      STOP_WAIT = 30
      # const: seconds between a guarded run's limit checks while a step is silent
      MONITOR_POLL = 15
      # The result line each command prints, and the count it reports
      # (the passages a run under a passages limit processed).
      PROCESSED = { "embed" => /\Aembedded ([\d,]+) passages/, "lemma" => /\Alemmatized ([\d,]+) passages/ }.freeze

      # May +started_by+ (RunCards.started_by) start a long run? The ONE
      # predicate: the owner always; the loop only under a written
      # approval (+approval+: the matching RunApprovals::Approval the
      # Control found — its limits are checked there and by the runner).
      def self.may_start?(started_by, approval: nil) = started_by == "owner" || !approval.nil?

      # The run-card gateway over +local_dir+.
      def self.cards(local_dir) = RunCards.new(dir: RunCards.dir(local_dir))

      # The run-approval gateway over +local_dir+.
      def self.approvals(local_dir) = RunApprovals.new(dir: RunApprovals.dir(local_dir))

      # The card id of the run this process is a step of (nil = none).
      def self.parent_id(env: ENV)
        value = env.fetch(PARENT_ENV, "").to_s.strip
        value.empty? ? nil : value
      end

      # +whole_index+: the price includes a whole-index shadow rebuild (the
      # load's index step passes the rewrite ceiling) — the periodic load
      # rule never starts one between slices (Trickle's periodic_load!).
      Price = Data.define(:seconds, :note, :whole_index) do
        def initialize(seconds:, note:, whole_index: false) = super
        def priced? = !seconds.nil?
        def render = priced? ? "~#{Nabu::Eta.format_seconds(seconds)} (#{note})" : note
      end

      # A load's index step as the price sees it before the parse
      # (LongRuns.index_forecast): +forecast+ the Indexer::LoadForecast for
      # +added_rows+ (the fetched payloads × +per_document+, the source's
      # mean passages per document), or nil with +reason+ saying why the
      # step cannot be scaled.
      IndexForecast = Data.define(:forecast, :added_rows, :per_document, :reason) do
        def scalable? = !forecast.nil?
      end

      # A load's price, read from the stage-timings ledger, SCALED to what
      # this load will read and write (the proportionality law; MEASURED
      # 2026-12-08: a wellcome load priced at its last run — 5m27s, "not
      # scaled" — took 2h27m). Two parts, each scaled or the load unpriced:
      #
      #   - the parse+load: the source's latest load stage (Eta.for, kind
      #     sync, stage load) scaled from the rows that run read to those
      #     plus +added+ (the payloads a crawl added since); without
      #     +added+ or a recorded row count it cannot be scaled;
      #   - the index step: the write unit +index+ forecasts (an append of
      #     the added rows on the sidecar-diff grain, or the whole-slice
      #     rewrite — and past the ceiling the whole-index shadow, priced
      #     IN the figure and flagged whole_index) priced by its rows
      #     (IndexPreflight.price_load_index); no forecast, no price.
      #
      # A part that cannot be scaled leaves the load UNPRICED, the note
      # saying which and why with the last-run figures labeled as such —
      # never a last run's small number offered as the price.
      def self.load_price(ledger, slug:, added: nil, index: nil)
        basis = Nabu::Eta.for(ledger, kind: "sync", scope: slug, stage: "load")
        return Price.new(seconds: nil, note: "unpriced — the ledger holds no load timing for #{slug}") unless
          basis.real?

        rows = basis.basis_rows&.positive? && added ? basis.basis_rows + added : nil
        load = rows ? Nabu::Eta.for(ledger, kind: "sync", scope: slug, stage: "load", rows: rows) : basis
        load_text = "load #{load.render.delete_suffix(')')}#{scale_note(load, added)})"
        unless load.scaled_rows
          return Price.new(seconds: nil, note: "unpriced — the parse+load cannot be scaled to this load; " \
                                               "ledger: #{load_text}")
        end
        unless index&.scalable?
          reason = index&.reason || "no index forecast was taken"
          return Price.new(seconds: nil, note: "unpriced — the index step cannot be scaled (#{reason}); " \
                                               "ledger: #{load_text}")
        end

        stages = Nabu::IndexPreflight.price_load_index(ledger, slug: slug, forecast: index.forecast)
        whole = stages.any? { |stage| stage.stage == Nabu::IndexPreflight::SHADOW_STAGE }
        Price.new(seconds: load.seconds + stages.sum(&:seconds), whole_index: whole,
                  note: "ledger: #{load_text} + index ~#{Nabu::Eta.format_seconds(stages.sum(&:seconds))} " \
                        "(#{index_words(index, stages)})")
      end

      def self.index_words(index, stages)
        write = index.forecast.write
        rows = "~#{Nabu::Eta.commas(index.added_rows)} rows (~#{index.per_document.round(1)} passages/document)"
        words = stages.map { |stage| "#{stage.stage} #{stage.ledgered ? 'scaled' : 'UNPRICED floor'}" }.join(" + ")
        return "#{words}: the append of #{rows}" if write.path == :append

        line = "#{words}: the whole-slice #{write.path} — #{Nabu::Eta.commas(write.written)} written, " \
               "#{Nabu::Eta.commas(write.deleted)} deleted"
        return line unless write.path == :shadow

        "#{line}, past the #{Nabu::Eta.commas(Nabu::Store::Indexer::REWRITE_CEILING)}-row rewrite ceiling: " \
          "INCLUDING the whole-index shadow rebuild over ~#{Nabu::Eta.commas(index.forecast.shadow_rows)} rows"
      end
      private_class_method :index_words

      # The load's index forecast from this box's stores, read-only
      # (IndexForecast note). +added+ nil (what was fetched since is not
      # counted) or a source with no documents on record yet cannot be
      # scaled; neither can an index that takes no incremental step.
      def self.index_forecast(config, slug:, added:)
        unscalable = ->(reason) { IndexForecast.new(forecast: nil, added_rows: nil, per_document: nil, reason: reason) }
        return unscalable.call("what was fetched since is not counted here") if added.nil?
        unless File.exist?(config.catalog_path) && File.exist?(config.fulltext_path)
          return unscalable.call("no catalog or fulltext index on this box yet")
        end

        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
        per_document = passages_per_document(catalog, slug) or
          return unscalable.call("#{slug} has no documents on record to size its passages per document")

        added_rows = (added * per_document).ceil
        forecast = Nabu::Store::Indexer.fts_load_forecast(catalog: catalog, fulltext: fulltext, slug: slug,
                                                          added_rows: added_rows)
        return unscalable.call("the index takes no incremental step (the full-rebuild fallback)") if forecast.nil?

        IndexForecast.new(forecast: forecast, added_rows: added_rows, per_document: per_document, reason: nil)
      ensure
        fulltext&.disconnect
        catalog&.disconnect
      end

      # The source's mean live passages per live document (the O(1)
      # source_aggregates row), or nil when it has none on record.
      def self.passages_per_document(catalog, slug)
        source_id = catalog[:sources].where(slug: slug).get(:id) or return nil
        return nil unless Nabu::Store::SourceAggregates.available?(catalog)

        row = Nabu::Store::SourceAggregates.fetch(catalog, source_id)
        row.documents_count.to_i.positive? ? row.passages_count.to_f / row.documents_count : nil
      end
      private_class_method :passages_per_document

      def self.scale_note(load, added)
        return "; not scaled: the last run recorded no row count" unless load.basis_rows&.positive?
        return "; not scaled: what was fetched since is not counted here" unless load.scaled_rows

        ": those + the #{Nabu::Eta.commas(added)} payload(s) the crawl added"
      end
      private_class_method :scale_note

      # A command kind's price from the ledger, by the reader its command
      # already uses: embed — the latest encode stage scaled to +owed+
      # passages (the cheap census's count, or the run's passages
      # allotment when smaller) plus the latest census stage; maintain —
      # the last index maintain run (IndexWatcher.ledger_estimate, the
      # price `index maintain` stamps on its own card); lemma and reuse —
      # the latest stages recorded under their kind and scope. No row =
      # unpriced, said plainly.
      def self.command_price(ledger, kind:, scope:, owed: nil)
        case kind
        when "embed" then embed_price(ledger, owed)
        when "maintain"
          seconds = Nabu::IndexWatcher.ledger_estimate(ledger, kind: Nabu::Store::IndexMaintenance::KIND) if ledger
          return Price.new(seconds: seconds, note: "ledger: the last index maintain run") if seconds

          Price.new(seconds: nil, note: "unpriced — the ledger holds no index maintain timing")
        else
          rows = Nabu::Store::StageTimings.latest_per_stage(ledger, kind: kind).select { |row| row[:scope] == scope }
          seconds = rows.sum { |row| row[:seconds].to_f }
          return Price.new(seconds: seconds, note: "ledger: #{rows.size} #{kind} stage(s) of #{scope}") if
            seconds.positive?

          Price.new(seconds: nil, note: "unpriced — the ledger holds no #{kind} timing for #{scope}")
        end
      end

      def self.embed_price(ledger, owed)
        encode = Nabu::Eta.for(ledger, kind: Ops::EmbedTimings::KIND, scope: Ops::EmbedTimings::SCOPE,
                                       stage: "encode", rows: owed)
        return Price.new(seconds: nil, note: "unpriced — the ledger holds no embed encode timing") unless
          encode.real? && owed

        census = Nabu::Eta.for(ledger, kind: Ops::EmbedTimings::KIND, scope: Ops::EmbedTimings::SCOPE,
                                       stage: "census")
        seconds = encode.seconds + census.seconds.to_f
        Price.new(seconds: seconds, note: "ledger: encode #{encode.render} for #{Nabu::Eta.commas(owed)} owed " \
                                          "passage(s) (the cheap census, a lower bound) + census " \
                                          "#{census.real? ? census.render : 'unrecorded'}")
      end
      private_class_method :embed_price

      # The kind's store-size meter (the bytes limit): a callable returning
      # the store's size in bytes, nil for a kind without one.
      def self.size_meter(config, kind:, scope:)
        case kind
        when "embed" then -> { [config.vectors_path, "#{config.vectors_path}-wal"].sum { |p| file_size(p) } }
        when "lemma" then -> { tree_size(File.join(Nabu::LemmaShelf.dir(config), scope.to_s)) }
        when "reuse" then -> { tree_size(Nabu::Store::ReusePostings.root(config)) }
        end
      end

      def self.file_size(path) = File.file?(path) ? File.size(path) : 0

      def self.tree_size(dir)
        Dir.glob(File.join(dir, "**", "*"), File::FNM_DOTMATCH).sum { |path| file_size(path) }
      end

      # The `bin/nabu` steps of a command kind's run. +passages+: the
      # run's passages allotment under an approval (nil = none), handed
      # to the command's own --limit.
      def self.command_steps(kind, scope, passages: nil)
        limit = passages ? ["--limit", passages.to_i.to_s] : []
        case kind
        when "embed" then [["embed", [BIN, "embed", *limit]]]
        when "lemma" then [["lemma-enrich", [BIN, "lemma-enrich", scope, *limit]]]
        when "reuse" then [["reuse build", [BIN, "reuse", "build", scope]]]
        when "maintain" then [["index maintain", [BIN, "index", "maintain"]]]
        else raise Refused, "#{kind} is not a command kind (#{COMMAND_KINDS.join(', ')})"
        end
      end

      # The detached load child's entry (spawned by Control through
      # DetachedSpawn): a new session, the queued card taken as this run
      # (a card that cannot be taken — cancelled, started twice — refuses
      # the run), INT/TERM turned into the stop.
      def self.load_main(slug, card_id, approval_id = nil)
        child_main("load", slug, card_id, approval_id) do |config, card, guard|
          registry = Nabu::SourceRegistry.load(config.sources_path)
          entry = registry[slug] or raise Refused, "unknown source: #{slug}"
          finished = load_finished(-> { unloaded_backlog(config, registry, slug) })
          LoadRun.new(slug: slug, deferred: entry.index_deferred?, card: card, guard: guard, whole_index: true,
                      finished: finished)
        end
      end

      # The detached child of a command kind (embed, lemma, reuse,
      # maintain): as load_main, its one step the kind's command.
      def self.run_main(kind, scope, card_id, approval_id = nil)
        child_main(kind, scope, card_id, approval_id) do |_config, card, guard|
          StepRun.new(kind: kind, scope: scope, steps: command_steps(kind, scope, passages: guard&.passages),
                      card: card, guard: guard, finished: command_finished(kind))
        end
      end

      # WHEN AN APPROVAL'S JOB IS FINISHED (architecture §20; the approval
      # then closes by itself unless standing) — conservative, per kind:
      #
      #   crawl     the crawl reported its cone exhausted (every lane;
      #             Trickle::Runner's own stop reason) — a crawl that stopped
      #             for any other reason (a limit, a stop, an outage, a
      #             zero-yield budget, a give-up) leaves it in force
      #   load      the load's run ended finished, exit 0, AND the source's
      #             unloaded backlog then reads 0 (the run roster's measure;
      #             unmeasured = not finished)
      #   embed, lemma
      #             the run ended finished, exit 0: it ran out of work (a
      #             run that reached its passages allotment ends stopped)
      #   reuse, maintain
      #             the run ended finished, exit 0 (a one-shot job)
      #
      # Each returns a callable (state, exit status) → the one line saying
      # what finished, or nil.
      def self.command_finished(kind)
        lambda do |state, exit_status|
          next nil unless state == "finished" && exit_status.to_i.zero?

          "the #{kind} run ended succeeded#{' — nothing left owed' if %w[embed lemma].include?(kind)}"
        end
      end

      # +backlog+: → the source's unloaded backlog now (nil = unmeasured).
      def self.load_finished(backlog)
        lambda do |state, exit_status|
          next nil unless state == "finished" && exit_status.to_i.zero?

          left = backlog.call
          left&.zero? ? "the load ended succeeded with no backlog" : nil
        end
      end

      # The unloaded backlog the run roster measures for +slug+ (nil when
      # it is no paced-crawl source or nothing is measured).
      def self.unloaded_backlog(config, registry, slug)
        require_relative "run_roster"
        roster = RunRoster.new(registry: registry, canonical_dir: config.canonical_dir,
                               local_dir: config.local_dir, ledger: LoadBacklog.ledger(config.history_path),
                               documents: RunRoster.documents_reader(catalog_path: config.catalog_path))
        roster.row(slug)&.unloaded&.unloaded
      end

      def self.child_main(kind, scope, card_id, approval_id)
        Process.setsid
        $stdout.sync = true
        $stderr.sync = true
        config = Nabu::Config.load
        card = RunCards::Recorder.new(cards: cards(config.local_dir),
                                      warn: ->(line) { warn("#{Time.now.utc.iso8601} #{line}") })
        raise Refused, "run card #{card_id} could not be taken (no longer queued?)" unless
          card.adopt!(card_id, pid: Process.pid)

        ENV[PARENT_ENV] = card_id
        guard = approval_id && RunApprovals::Guard.begin!(
          approvals: approvals(config.local_dir), approval_id: approval_id, run_id: card_id, pid: Process.pid,
          size: size_meter(config, kind: kind, scope: scope)
        )
        run = yield(config, card, guard)
        %w[TERM INT].each { |signal| trap(signal) { run.request_stop! } }
        exit(run.run!)
      rescue Refused, RunApprovals::Refused => e
        card&.finish!(state: "finished", exit_status: 1, result: "#{kind} #{scope} refused: #{e.message}")
        warn("#{Time.now.utc.iso8601} REFUSED #{kind} #{scope}: #{e.message}")
        exit 1
      end
      private_class_method :child_main

      # A detached run's body, testable in-process: each step a `bin/nabu`
      # subprocess streamed into the log (Shell.stream), the card beaten on
      # every line, finished with one result line. A stop request ends the
      # run at the next step boundary; the group SIGINT a `runs stop` sends
      # interrupts the step in flight, which then reads stopped.
      #
      # Under an approval (+guard+, a RunApprovals::Guard) the run holds to
      # its allotment: the guard is asked on every output line and, while
      # a step is silent, by the monitor thread every MONITOR_POLL seconds;
      # at an hours or bytes limit (or a revocation) the run interrupts its
      # own process group — the step in flight stops the way `runs stop`
      # stops it — and ends "stopped", exit 0, its result line naming the
      # limit. A passages allotment is the command's own --limit; a run
      # that processed all of it ends "stopped" the same way. What the run
      # consumed is written back to the approval at its end.
      class StepRun
        include Nabu::DurationFormat

        MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
        GROUP_INT = -> { Process.kill("INT", -Process.getpgrp) }
        MONITOR = lambda do |run|
          Thread.new do
            loop do
              sleep MONITOR_POLL
              run.check_limit!
            end
          end
        end

        # +finished+: (state, exit status) → the line saying the approval's
        # job is done (LongRuns.command_finished / load_finished), nil when
        # it is not; told to the guard at the end (nil = never finished).
        def initialize(kind:, scope:, steps:, card:, out: $stdout, streamer: Nabu::Shell.method(:stream),
                       clock: MONOTONIC, now: -> { Time.now.utc }, guard: nil, interrupt: GROUP_INT,
                       monitor: MONITOR, finished: nil)
          @kind = kind
          @finished = finished
          @scope = scope
          @steps = steps
          @card = card
          @out = out
          @streamer = streamer
          @clock = clock
          @now = now
          @guard = guard
          @interrupt = interrupt
          @monitor = monitor
          @stop = false
          @limit = nil
          @processed = nil
          @mutex = Mutex.new
        end

        attr_reader :steps

        def request_stop! = @stop = true

        # Ask the guard (no-op without one); on a limit, interrupt the
        # step in flight once.
        def check_limit!
          return if @guard.nil?

          @mutex.synchronize do
            next if @limit

            reason = @guard.check
            next unless reason

            @limit = reason
            line("LIMIT #{reason}")
            @interrupt.call
          end
        end

        # The exit status: 0 done (or stopped at its limit), 130 stopped,
        # the failing step's otherwise. The card (and an approval's entry)
        # closes on EVERY way out: an error no step outcome names — or an
        # interrupt outside a step's subprocess — still writes the END
        # line and the finish (stopped 130 for an interrupt, finished 1
        # otherwise), then propagates.
        def run!
          started = @clock.call
          watcher = @guard && @monitor.call(self)
          state, exit_status, detail = drive
          close(state, exit_status, detail, started)
        ensure
          watcher&.kill
          if !@closed && $ERROR_INFO
            state, exit_status, detail = escaped($ERROR_INFO)
            close(state, exit_status, detail, started)
          end
        end

        private

        def close(state, exit_status, detail, started)
          @closed = true
          elapsed = format_duration(@clock.call - started.to_f)
          result = "#{@kind} #{@scope} #{detail} (#{elapsed})"
          line("END #{result}")
          @guard&.finish!(ending: state, passages: @processed, finished: job_finished(state, exit_status))
          @card.finish!(state: state, exit_status: exit_status, result: result)
          exit_status
        end

        def job_finished(state, exit_status)
          return nil if @guard.nil? || @finished.nil?

          @finished.call(state, exit_status)
        rescue Nabu::Error, SystemCallError, Sequel::Error => e
          line("NOTE the approval's job could not be judged finished (#{e.class}: #{e.message}) — it stays in force")
          nil
        end

        def escaped(error)
          where = @label ? " during #{@label}" : ""
          return ["stopped", 130, "interrupted#{where} (#{error.class})"] if error.is_a?(SignalException)

          ["finished", 1, "did NOT complete#{where} (#{error.class}: #{utf8(error.message).lines.first&.chomp})"]
        end

        # A streamed line as text: Shell.stream yields the pipe's raw
        # chunks (BINARY), which no UTF-8 literal may be joined to.
        def utf8(text) = text.to_s.dup.force_encoding(Encoding::UTF_8).scrub("�")

        def drive
          steps.each do |label, argv|
            check_limit!
            return ["stopped", 0, "stopped at its limit before #{label} — #{@limit}"] if @limit
            return ["stopped", 130, "stopped on request before #{label}"] if @stop

            outcome = step(label, argv)
            return outcome if outcome
          end
          done = "done: #{steps.map(&:first).join(' + ')}#{" — last: #{@last}" if @last}"
          reached = @guard && @processed && @guard.passages_reason(@processed)
          return ["stopped", 0, "stopped at its limit — #{reached}; #{done}"] if reached

          ["finished", 0, done]
        end

        # nil when the step succeeded; the run's [state, exit, detail] otherwise.
        def step(label, argv)
          line("STEP #{label}: #{argv.drop(1).join(' ')}")
          @label = label
          @last = nil
          @streamer.call(*argv) do |text|
            @out.print("  #{text}")
            take(text)
            @card.beat!
            check_limit!
          end
          @label = nil
          line("DONE #{label}")
          nil
        rescue Nabu::Shell::Error => e
          @label = nil
          return ["stopped", 0, "stopped at its limit during #{label} — #{@limit}"] if @limit
          return ["stopped", 130, "stopped on request during #{label}"] if @stop

          ["finished", e.status || 1,
           "failed at #{label} (exit #{e.status || '?'}): #{@last || utf8(e.message).lines.first&.chomp}"]
        end

        def take(text)
          stripped = utf8(text).strip
          return if stripped.empty?

          @last = stripped
          count = PROCESSED[@kind]&.match(stripped)
          @processed = count[1].delete(",").to_i if count
        end

        def line(text) = @out.puts("#{@now.call.utc.iso8601} #{text}")
      end

      # The load child's body: the parse-only sync, then the deferred
      # refresh when the source's index policy is deferred.
      #
      # == A dead index step heals itself
      #
      # When the run loses its index writer — the `index refresh` step
      # fails, or the sync step fails after the index watcher's hygiene
      # reported its slice left pending (the writer killed on a stall, or
      # dead without a clean finish) — the run announces one HEAL line and
      # runs the index refresh ONCE more over the pending marker. A heal
      # that succeeds lets the run go on (exit 0, the HEAL line in its
      # log); a second failure ends it failed, its result line naming the
      # one command that heals it, with no flags (IndexPreflight's heal
      # note). A stop or a limit is never healed. The periodic and
      # follow-up loads of a crawl (Ops::Trickle, CrawlFollowUp) run this
      # same body, so they heal the same way.
      class LoadRun < StepRun
        HEAL_LABEL = "index refresh"
        # The index watcher's hygiene line for a slice it left pending.
        PENDING_LINE = /index watcher: hygiene: .*left pending/

        # whole_index: an explicitly started load (the owner's own start,
        # or a start under the owner's written approval) IS the priced
        # acceptance of whatever index pass the load needs, so its sync
        # step may take the whole-index shadow off a terminal. The loads a
        # crawl starts for itself were never priced for that: they leave
        # the flag off and a shadow is held with its price line.
        def initialize(slug:, deferred:, card:, whole_index: false, **rest)
          steps = LoadRun.steps_for(slug, deferred, whole_index: whole_index)
          super(kind: "load", scope: slug, steps: steps, card: card, **rest)
        end

        # [label, argv] per step. --accept-long: the start of a long run
        # (the owner's, or under the owner's approval) is the acceptance
        # the inline-budget gate asks for; every other preflight refusal (a
        # deadline that cannot cover a forecast shadow) still stands and
        # ends the run with its own line.
        def self.steps_for(slug, deferred, whole_index: false)
          argv = [BIN, "sync", slug, "--parse-only", "--accept-long"]
          argv << "--allow-whole-index" if whole_index
          sync = ["sync --parse-only", argv]
          refresh = ["index refresh", [BIN, "index", "refresh", slug, "--accept-long"]]
          deferred ? [sync, refresh] : [sync]
        end

        # The heal step's argv: the deferred step's own refresh.
        def self.heal_argv(slug) = steps_for(slug, true).last.last

        # The sync's stop line for an index step it held before the
        # whole-index shadow (SyncRunner::IndexHeld#line).
        INDEX_HELD_LINE = /index step HELD/
        # The words a load's result carries when its index step was held:
        # the roster and the crawl's log read them (RunRoster::Table).
        INDEX_HELD_WORDS = "index step HELD"

        # The result note of a load whose sync held its index step: the
        # sync exits 0 (the load is in), so the run is done — but the
        # slice is left pending, and nothing runs that step by itself.
        def self.index_held_note(slug)
          "#{INDEX_HELD_WORDS}: the whole-index pass was not started, the slice waits for it — " \
            "run it with: #{Nabu::IndexWatcher.heal_command(slug)}"
        end

        private

        def drive
          state, exit_status, detail = super
          return [state, exit_status, detail] unless @index_held && state == "finished" && exit_status.zero?

          [state, exit_status, "#{detail}; #{LoadRun.index_held_note(@scope)}"]
        end

        def step(label, argv)
          @slice_left_pending = false
          outcome = super
          return outcome if outcome.nil? || outcome.first == "stopped"
          return outcome unless label == HEAL_LABEL || @slice_left_pending

          heal = LoadRun.heal_argv(@scope)
          line("HEAL #{@scope}: #{label} lost its index step (#{outcome.last}) — running the index refresh once " \
               "more as a heal over the pending slice")
          healed = super(HEAL_LABEL, heal)
          return healed if healed.nil? || healed.first == "stopped"

          [healed[0], healed[1], "#{healed[2]} — after one heal retry; heal with: " \
                                 "#{Nabu::IndexWatcher.heal_command(@scope)}"]
        end

        def take(text)
          super
          @slice_left_pending = true if utf8(text).match?(PENDING_LINE)
          @index_held = true if utf8(text).match?(INDEX_HELD_LINE)
        end
      end

      # Ruling (3): a finished APPROVED crawl (started by the owner, or
      # under a written approval) that added payloads loads them itself —
      # that ONE source's load (LoadRun) in the crawl's own detached
      # process — but only while nothing else writes: any live run that is
      # not fetch-only (a sync, a load, an index writer, a side-store
      # writer, a rebuild — or a kind the table does not know) holds it
      # back, as does any refusal of the overlap table. A held load stays
      # the QUEUED card the crawl wrote, the reason on it; an unapproved
      # crawl's card stays queued exactly as before. The load runs with
      # the crawl's starter on its card and needs no approval of its own:
      # the ruling grants it.
      #
      # +added+: the payloads the crawl added (its SUMMARY's +N held) — the
      # load's price scales by it (LongRuns.load_price). +index_forecast+:
      # added → the load's IndexForecast (LongRuns.index_forecast over the
      # box's stores; nil = none taken, the load then unpriced). +streamer+
      # and +signals+ are the default load's seams (the suite runs the real
      # LoadRun over a stand-in command and traps no signal).
      class CrawlFollowUp
        def initialize(cards:, slug:, deferred:, started_by:, approval_id:, out:, ledger: -> {}, load_runner: nil,
                       added: nil, streamer: Nabu::Shell.method(:stream), signals: %w[TERM INT],
                       index_forecast: nil)
          @cards = cards
          @slug = slug
          @deferred = deferred
          @started_by = started_by
          @approval_id = approval_id
          @out = out
          @ledger = ledger
          @load_runner = load_runner || method(:default_load)
          @added = added
          @streamer = streamer
          @signals = signals
          @index_forecast = index_forecast
        end

        def approved? = @started_by == "owner" || !@approval_id.nil?

        # :none (nothing to load), :queued (an unapproved crawl), :held
        # (something else writes) or :loaded (the load ran here).
        def run!(card_id)
          return :none if card_id.nil?
          return :queued unless approved?

          blocker = writer(@cards.live)
          return hold(card_id, blocker) if blocker

          load!(card_id)
        end

        private

        def writer(live)
          busy = live.find { |card| RunAdmission::CLASSES[card.kind] != :fetch_only }
          return RunAdmission::LiveRun.from_card(busy).describe if busy

          verdict = RunAdmission.decide(kind: "load", scope: @slug, live: live)
          verdict.admit? ? nil : verdict.reason
        end

        def hold(card_id, blocker)
          note = "held: #{blocker} — a finished crawl loads only while nothing else writes; " \
                 "start it with: bin/nabu runs start #{card_id}"
          @cards.note!(card_id, note: note)
          line("HELD load of #{@slug} (run card #{card_id}) — #{note}")
          :held
        rescue RunCards::Error => e
          line("HELD load of #{@slug} (run card #{card_id}) — #{blocker}; the card's note could not be written " \
               "(#{e.message})")
          :held
        end

        def load!(card_id)
          cost = load_price
          log = @cards.log_path(card_id)
          @cards.prime!(card_id, started_by: @started_by, log: log, price_seconds: cost.seconds,
                                 price_note: cost.note)
          recorder = RunCards::Recorder.new(cards: @cards, warn: ->(text) { line(text) })
          return hold(card_id, "its card could not be taken") unless recorder.adopt!(card_id, pid: Process.pid)

          line("LOAD #{@slug} (run card #{card_id}) — the finished crawl loads what it fetched; log: #{log}")
          status = File.open(log, "a") do |io|
            io.sync = true
            @load_runner.call(slug: @slug, deferred: @deferred, card: recorder, out: io)
          end
          line("LOADED #{@slug} (run card #{card_id}): exit #{status} — #{@cards.find(card_id)&.result}")
          :loaded
        rescue RunCards::Error => e
          line("HELD load of #{@slug} (run card #{card_id}) — #{e.message}")
          :held
        end

        def load_price
          ledger = @ledger.call
          LongRuns.load_price(ledger, slug: @slug, added: @added, index: @index_forecast&.call(@added))
        ensure
          ledger&.disconnect
        end

        def default_load(slug:, deferred:, card:, out:)
          ENV[PARENT_ENV] = card.id
          run = LoadRun.new(slug: slug, deferred: deferred, card: card, out: out, streamer: @streamer)
          @signals.each { |signal| trap(signal) { run.request_stop! } }
          run.run!
        end

        def line(text) = @out.puts("#{Time.now.utc.iso8601} #{text}")
      end

      # The control surface: `nabu runs start|stop|approve` and the
      # trickle aliases.
      class Control
        include Nabu::DurationFormat

        # +ledger+: a callable returning a read-only ledger handle (or nil);
        # the caller disconnects nothing — Control does. +trickle+: slug →
        # Trickle::Control (the crawl kind's own start/stop, messages and
        # all). +measure+: (kind, scope) → the cheap census
        # (EmbedBacklog::Count) of an embed run, nil for other kinds.
        # +size+: (kind, scope) → the kind's store-size meter or nil.
        # +started_by+: who is calling (RunCards.started_by — the owner only
        # at a terminal); +terminal+: whether it is typed at one (recorded
        # on what it writes).
        def initialize(config:, registry:, cards:, out: $stdout, started_by: RunCards.started_by,
                       terminal: RunCards.at_terminal?,
                       spawner: DetachedSpawn.method(:spawn), alive: ProcessProbe.method(:alive?),
                       sleeper: ->(seconds) { sleep(seconds) }, signal: ->(sig, pid) { Process.kill(sig, -pid) },
                       ledger: nil, trickle: nil, approvals: nil, measure: nil, size: nil, backlog: nil,
                       index_forecast: nil)
          @config = config
          @registry = registry
          @cards = cards
          @out = out
          @started_by = started_by
          @terminal = terminal
          @spawner = spawner
          @alive = alive
          @sleeper = sleeper
          @signal = signal
          @ledger = ledger || -> { default_ledger }
          @trickle = trickle || ->(slug) { default_trickle(slug) }
          @approvals = approvals || RunApprovals.new(dir: RunApprovals.dir(config.local_dir), alive: alive)
          @measure = measure || ->(kind, _scope) { default_measure(kind) }
          @size = size || ->(kind, scope) { LongRuns.size_meter(config, kind: kind, scope: scope) }
          @backlog = backlog || ->(slug) { default_backlog(slug) }
          @index_forecast = index_forecast ||
                            ->(slug, added) { LongRuns.index_forecast(config, slug: slug, added: added) }
        end

        attr_reader :approvals

        # `nabu runs start KIND SCOPE`: the scope checked, the starter rule
        # (the loop: a matching approval in force, else +request+ — a
        # Request — filed as a numbered request), then the kind's start.
        def start!(kind:, scope:, request: nil)
          raise Refused, "#{kind} is not a kind this runner starts (#{STARTABLE.join(', ')})" unless
            STARTABLE.include?(kind)

          scope = resolve_scope(kind, scope)
          approval = authorize!(kind, scope, request)
          case kind
          when "crawl" then start_crawl(@registry[scope], approval: approval)
          when "load" then start_load(@registry[scope], approval: approval)
          else start_command(kind, scope, approval: approval)
          end
        end

        # `nabu runs start ID`: a queued card starts as its own run.
        def start_card!(card, request: nil)
          raise Refused, "run card #{card.id} is #{card.state}, not queued — only a queued card starts by id" unless
            card.queued?
          raise Refused, "a queued #{card.kind} card is not one this runner starts" unless card.kind == "load"

          entry = @registry[card.scope] or raise Refused, "unknown source: #{card.scope}"
          approval = authorize!(card.kind, card.scope, request)
          start_load(entry, card_id: card.id, approval: approval)
        end

        # `nabu runs approve KIND SCOPE ...`: the owner's approval nobody
        # requested, with the price the run announces now. Refuses the loop
        # before anything is measured. +standing+: it does not close when
        # its job finishes.
        def approve!(kind:, scope:, limits:, words:, standing: false)
          raise Refused, RunApprovals::OWNER_ONLY unless @started_by == "owner"
          raise Refused, "#{kind} is not a kind this runner starts (#{STARTABLE.join(', ')})" unless
            STARTABLE.include?(kind)

          scope = resolve_scope(kind, scope)
          price = approval_price(kind, scope, limits)
          id = @approvals.approve!(kind: kind, scope: scope, limits: limits, words: words, price_seconds: price.seconds,
                                   price_note: price.note, started_by: @started_by, terminal: @terminal,
                                   standing: standing)
          number = @approvals.find!(id).number
          @out.puts("approved #{kind} #{scope} (#{id}): up to #{limits.render} — approval #{number}" \
                    "#{', standing' if standing}")
          @out.puts("price now: #{price.render}")
          @out.puts("the loop may start it (and restart it if it dies) within those limits: " \
                    "bin/nabu runs start #{kind} #{scope}; cancel: bin/nabu no #{number}")
          id
        rescue RunApprovals::Refused => e
          raise Refused, e.message
        end

        # The crawl kind (and `rake trickle:start`): the trickle's own start.
        # A crawl its adapter declares suspended (PacedCrawl.suspension —
        # the declaration the roster reads) is refused before anything is
        # built or spawned; there is no override. +started_by+: the starter
        # the crawl's card records (default: who is calling) — a crawl a
        # transfer paused and restarts keeps its own card's starter.
        def start_crawl(entry, approval: nil, started_by: nil)
          adapter = entry.build_adapter
          reason = PacedCrawl.suspension(adapter.class)
          raise Refused, "#{entry.slug} is #{PacedCrawl.suspension_note(reason)}" if reason

          parked = PacedCrawl.parking(adapter.class)
          raise Refused, "#{entry.slug} is #{PacedCrawl.parked_note(parked)}" if parked

          unpriced = Price.new(seconds: nil, note: "unpriced")
          fit!(approval, price: unpriced, kind: "crawl", scope: entry.slug) if approval
          canonical = File.join(@config.canonical_dir, entry.slug)
          engines = adapter.respond_to?(:paced_crawls) ? adapter.paced_crawls(canonical) : {}
          refuse_listless!(entry.slug, adapter, engines)
          trickle = @trickle.call(entry.slug)
          trickle.start!(engines: engines, approval: approval&.id, started_by: started_by || @started_by)
        rescue Trickle::Refused => e
          raise Refused, e.message
        end

        # A crawl needs a list to walk: a source holding none (every lane's
        # census empty — its sync never fetched it) whose adapter cannot
        # fetch one at crawl start (no PacedCrawl.seeds_census? hook) is
        # refused here, read offline; with the hook the runner seeds it.
        def refuse_listless!(slug, adapter, engines)
          return if engines.empty? || PacedCrawl.seeds_census?(adapter)
          return unless engines.values.all?(&:universe_empty?)

          raise Refused, "#{slug} holds no crawl list (every lane's census is empty) and its adapter cannot fetch " \
                         "one at crawl start — `bin/nabu sync #{slug}` fetches it (or its manual drop brings it)"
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
          when "load", *COMMAND_KINDS then stop_detached(card, wait || STOP_WAIT)
          else
            raise Refused, "a #{card.kind} run is not one this runner started — stop it where it runs (pid #{card.pid})"
          end
        end

        # A run log's stamped line (StepRun#line): its time and its text.
        STAMPED = /\A(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ) ((?:STEP|DONE|END|LIMIT|REFUSED)\b.*)\z/

        # `nabu runs reconcile ID`: a card that reads died (recorded running
        # or stopping) of a run this runner steps (load, or a command
        # kind) whose log's last stamped line is the DONE of its last step
        # — it completed and died before its finish write — closes
        # finished, exit 0, at that DONE's time, its result line saying it
        # was reconciled from the log and when. Anything else is refused
        # (`runs stop ID` still closes a died card as died). An approval
        # entry the run left open is the approvals' own to settle (a dead
        # pid is charged conservatively there).
        def reconcile!(card)
          unless card.state == "died" && !RunCards::ENDED_STATES.include?(card.recorded_state)
            raise Refused, "run card #{card.id} reads #{card.state} — only a died card is reconciled from its log"
          end

          labels = step_labels(card)
          first, last = stamped_ends(card)
          unless last && last[1] == "DONE #{labels.last}"
            seen = last ? "its log's last line is #{last[1].inspect}" : "its log holds no step line"
            raise Refused, "run card #{card.id}: #{seen}, not DONE #{labels.last} — it is not shown complete; " \
                           "close it as died with: bin/nabu runs stop #{card.id}"
          end

          done_at = last[0]
          result = "#{card.kind} #{card.scope} done: #{labels.join(' + ')} " \
                   "(#{format_duration(done_at - first[0])}) — reconciled from its log on " \
                   "#{Time.now.utc.iso8601} (its last line DONE #{labels.last} at #{done_at.iso8601}; pid " \
                   "#{card.pid} ended without its finish write)"
          @cards.reconcile!(card.id, finished_at: done_at, result: result)
          @out.puts("reconciled #{card.id}: finished, exit 0 — #{result}")
          :reconciled
        end

        private

        def step_labels(card)
          case card.kind
          when "load"
            entry = @registry[card.scope] or raise Refused, "unknown source: #{card.scope}"
            LoadRun.steps_for(card.scope, entry.index_deferred?).map(&:first)
          when *COMMAND_KINDS then LongRuns.command_steps(card.kind, card.scope).map(&:first)
          else raise Refused, "a #{card.kind} card is not one this runner's steps log — close it with runs stop"
          end
        end

        # The log's first and last stamped lines, [time, text] each.
        def stamped_ends(card)
          raise Refused, "run card #{card.id} names no readable log" unless card.log && File.file?(card.log)

          first = last = nil
          File.foreach(card.log, mode: "rb") do |raw|
            match = STAMPED.match(raw.dup.force_encoding(Encoding::UTF_8).scrub("�").chomp)
            next unless match

            last = [Time.iso8601(match[1]).utc, match[2]]
            first ||= last
          end
          [first, last]
        end

        # The run's scope, checked: a registered source (crawl, load), the
        # corpus (embed, maintain), a silver-lemma language (lemma — its
        # catalog code, so "la" and "lat" are one scope), a slug or urn
        # prefix (reuse — the build checks it).
        def resolve_scope(kind, scope)
          scope = scope.to_s.strip
          case kind
          when "crawl", "load" then @registry[scope] ? scope : raise(Refused, "unknown source: #{scope}")
          when "embed", "maintain"
            return scope if scope == "corpus"

            raise Refused, "#{kind} runs over the whole corpus — its scope is corpus, not #{scope.inspect}"
          when "lemma" then Nabu::LemmaEnrich.resolve_language(scope)
          else scope.empty? ? raise(Refused, "#{kind} needs a scope") : scope
          end
        rescue Nabu::Error => e
          raise if e.is_a?(Refused)

          raise Refused, e.message
        end

        # nil for the owner; the matching approval in force for the loop,
        # else a numbered request filed (Requested) or — without a reason
        # and a limit to ask — the refusal that says what is missing.
        # Several approvals in force of the same kind and scope never add
        # up: the newest alone governs.
        def authorize!(kind, scope, request = nil)
          approval = @started_by == "owner" ? nil : @approvals.matching(kind: kind, scope: scope).first
          return approval if LongRuns.may_start?(@started_by, approval: approval)

          file_request!(kind, scope, request)
        end

        # The loop's request in place of a start: filed with the price
        # computed now (or the waiting one of the same kind and scope
        # named); always raises — the run does not start.
        def file_request!(kind, scope, request)
          if request.nil? || request.why.to_s.strip.empty? || request.limits.none?
            raise Refused, "#{no_approval(kind, scope)} — to ask the owner, repeat the start with --why \"one " \
                           "line\" and the limit it asks (--hours N; embed and lemma also --passages, --bytes, " \
                           "--share PCT --of unembedded): it files a numbered request"
          end

          record, fresh = request_record!(kind, scope, request)
          answer = "the owner answers at a terminal: bin/nabu yes #{record.number} (or bin/nabu no #{record.number})"
          unless fresh
            raise Requested, "not started — request #{record.number} for #{kind} #{scope} already waits for the " \
                             "owner's answer (asked #{record.requested_at&.strftime('%Y-%m-%d')}, up to " \
                             "#{record.limits.render}); #{answer}"
          end

          raise Requested, "not started — no approval in force for #{kind} #{scope}; filed request " \
                           "#{record.number}: up to #{record.limits.render}, price now " \
                           "#{Price.new(seconds: record.price_seconds, note: record.price_note).render}; #{answer}"
        end

        def request_record!(kind, scope, request)
          price = approval_price(kind, scope, request.limits)
          @approvals.request!(kind: kind, scope: scope, limits: request.limits, why: request.why,
                              price_seconds: price.seconds, price_note: price.note, terminal: @terminal)
        rescue RunApprovals::Refused => e
          raise Refused, "#{no_approval(kind, scope)} — the request could not be filed: #{e.message}"
        end

        def no_approval(kind, scope)
          head = "#{OWNER_ONLY}; the loop starts one only under the owner's written approval"
          same = @approvals.all.select { |a| a.kind == kind }
          last = same.select { |a| a.scope == scope && a.closed? }.max_by { |a| [a.ended_at.to_f, a.number.to_i] }
          return "#{head} — the approval of #{kind} #{scope} was revoked (#{last.id})" if last&.revoked?
          if last
            return "#{head} — #{RunApprovals.label(last)} of #{kind} #{scope} closed on " \
                   "#{last.ended_at.strftime('%Y-%m-%d')}: #{last.closing}"
          end

          others = same.select(&:in_force?).map(&:scope).uniq
          if others.any?
            return "#{head} — none is in force for #{kind} #{scope}; the #{kind} approvals in force cover " \
                   "#{others.join(', ')} only (another scope needs its own approval)"
          end

          "#{head} — none is in force for #{kind} #{scope} (bin/nabu runs requests lists them)"
        end

        # The approval admits this run as priced and measured now: not
        # revoked, its whole measured, no live sibling, no limit spent,
        # and a priced run's price inside the hours left. (An unpriced run
        # is bounded by the runner's own enforcement of every limit.)
        def fit!(approval, price:, kind:, scope:)
          size_now = @size.call(kind, scope)&.call
          live = @approvals.live_entry(approval)
          raise Refused, "approval #{approval.id} already has a live run (#{live.id}, pid #{live.pid})" if live

          line = @approvals.refusal(approval, size_now: size_now)
          raise Refused, line if line

          left = @approvals.remaining(approval, size_now: size_now)
          return unless price.priced? && left.seconds && price.seconds > left.seconds

          raise Refused, "approval #{approval.id}: the run is priced #{price.render}, more than the " \
                         "#{Nabu::Eta.format_seconds(left.seconds)} its hours limit leaves"
        end

        def admit!(kind, scope)
          verdict = RunAdmission.decide(kind: kind, scope: scope, live: @cards.live)
          raise Refused, "the overlap table refuses: #{verdict.reason}" unless verdict.admit?

          verdict
        end

        def start_load(entry, card_id: nil, approval: nil)
          slug = entry.slug
          verdict = admit!("load", slug)
          price = price_for(slug)
          fit!(approval, price: price, kind: "load", scope: slug) if approval
          # A fresh start takes the source's standing queued card when one
          # waits (the start is that follow-up), else queues one to take.
          id = card_id || @cards.queue!(kind: "load", scope: slug, queued_by: "nabu runs start")
          steps = "sync --parse-only"
          steps += ", then index refresh (index policy deferred)" if entry.index_deferred?
          launch(script: LOAD_SCRIPT, args: [slug, id], id: id, price: price, approval: approval,
                 headline: "load #{slug}", steps: steps, verdict: verdict)
        end

        # The command kinds: the overlap table with the kind's own
        # admission kind, the share's whole measured at the approval's first
        # start (embed), the price for the run as bounded, the fit, then
        # the card and the child.
        def start_command(kind, scope, approval: nil)
          verdict = admit!(kind, scope)
          count = @measure.call(kind, scope)
          approval = measure_whole!(approval, count, kind, scope) if approval
          price = command_price_for(kind, scope, count, approval)
          fit!(approval, price: price, kind: kind, scope: scope) if approval
          id = @cards.queue!(kind: kind, scope: scope, queued_by: "nabu runs start")
          launch(script: RUN_SCRIPT, args: [kind, scope, id], id: id, price: price, approval: approval,
                 headline: "#{kind} #{scope}", steps: command_line(kind, scope), verdict: verdict, census: count)
        end

        def command_line(kind, scope)
          LongRuns.command_steps(kind, scope).map { |_, argv| argv.drop(1).join(" ") }.first
        end

        def measure_whole!(approval, count, kind, scope)
          return approval unless approval.whole_unmeasured?
          if count.nil?
            raise Refused, "approval #{approval.id}: the share's whole (#{approval.limits.share_of}) cannot be measured"
          end

          @approvals.record_whole!(approval.id, name: approval.limits.share_of, value: count.unembedded,
                                                run: "measured at a start of #{kind} #{scope}")
          @approvals.find!(approval.id)
        end

        # The price of the run as it will be bounded: an embed under a
        # passages allotment is priced for the smaller of its owed count
        # and that allotment.
        def command_price_for(kind, scope, count, approval)
          owed = count&.unembedded
          if approval && owed
            left = @approvals.remaining(approval, size_now: @size.call(kind, scope)&.call).passages
            owed = [owed, left].min if left
          end
          with_ledger { |ledger| LongRuns.command_price(ledger, kind: kind, scope: scope, owed: owed) }
        end

        def approval_price(kind, scope, limits)
          case kind
          when "crawl" then Price.new(seconds: nil, note: "unpriced — a crawl runs at its declared pace")
          when "load" then price_for(scope)
          else
            count = @measure.call(kind, scope)
            owed = count&.unembedded
            owed = [owed, (limits.share_percent * owed / 100.0).floor].min if owed && limits.share?
            owed = [owed, limits.passages].min if owed && limits.passages
            with_ledger { |ledger| LongRuns.command_price(ledger, kind: kind, scope: scope, owed: owed) }
          end
        end

        # Card, child, report — the one launch every detached kind shares.
        def launch(script:, args:, id:, price:, approval:, headline:, steps:, verdict:, census: nil)
          log = @cards.log_path(id)
          @cards.prime!(id, started_by: @started_by, log: log, price_seconds: price.seconds, price_note: price.note,
                            approval: approval&.id)
          pid = @spawner.call(script: script, args: approval ? [*args, approval.id] : args, log: log)
          unless DetachedSpawn.settled?(pid, alive: @alive, sleeper: @sleeper)
            tail = File.file?(log) ? File.readlines(log).last(8).join : ""
            raise Refused, "the #{headline.split.first} runner for #{headline.split.last} (pid #{pid}) exited at " \
                           "once — log tail:\n#{tail}"
          end

          @out.puts("#{headline} started (pid #{pid}) — #{steps}; run card #{id}")
          if census
            @out.puts("census: #{Nabu::Eta.commas(census.unembedded)} passage(s) unembedded at least " \
                      "(#{Nabu::Eta.commas(census.live)} live, #{Nabu::Eta.commas(census.embedded)} vectors)")
          end
          @out.puts("price: #{price.render}")
          @out.puts("under approval #{approval.id}: up to #{approval.limits.render} in all") if approval
          @out.puts("log: #{log}")
          @out.puts("stop: bin/nabu runs stop #{id}; watch: bin/nabu runs watch")
          verdict.notes.each { |note| @out.puts("note: #{note}") }
          pid
        end

        # A load's price scaled to the source's unloaded backlog (the run
        # roster's measure — what its crawls fetched since the last load)
        # and the index step that backlog forecasts; unpriced, said so,
        # when either cannot be scaled.
        def price_for(slug)
          added = @backlog.call(slug)
          index = @index_forecast.call(slug, added)
          with_ledger { |ledger| LongRuns.load_price(ledger, slug: slug, added: added, index: index) }
        end

        # The unloaded backlog the run roster measures for +slug+ (nil when
        # it is no paced-crawl source or nothing is measured).
        def default_backlog(slug) = LongRuns.unloaded_backlog(@config, @registry, slug)

        def with_ledger
          ledger = @ledger.call
          yield ledger
        ensure
          ledger&.disconnect
        end

        def stop_detached(card, wait)
          @cards.stopping!(card.id) unless card.state == "stopping"
          begin
            @signal.call("INT", card.pid)
          rescue Errno::ESRCH
            nil # gone between the read and the signal: the card reads died
          end
          if DetachedSpawn.exited_within?(card.pid, wait, alive: @alive, sleeper: @sleeper)
            result = @cards.find(card.id)&.result || "(no result line — the card reads died)"
            @out.puts("#{card.kind} #{card.scope} stopped (pid #{card.pid}): #{result}")
            return :stopped
          end

          @out.puts("stop requested for #{card.kind} #{card.scope} (pid #{card.pid}) — the step in flight is " \
                    "interrupted; bin/nabu runs show #{card.id} reads it")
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

        # The cheap embed census over the registry's embed scope, through
        # short read-only handles; nil for other kinds or without a catalog.
        def default_measure(kind)
          return nil unless kind == "embed" && File.file?(@config.catalog_path)

          catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
          vectors = Nabu::Store.connect(@config.vectors_path, readonly: true) if File.file?(@config.vectors_path)
          EmbedBacklog.count(catalog: catalog, vectors: vectors, slugs: @registry.embed_slugs)
        ensure
          vectors&.disconnect
          catalog&.disconnect
        end

        def default_trickle(slug)
          paths = Trickle::Paths.for(local_dir: @config.local_dir, slug: slug)
          Trickle::Control.new(paths: paths, canonical_dir: @config.canonical_dir, cards: @cards, out: @out,
                               positions: CrawlPositions.new(dir: paths.dir))
        end
      end

      # -- the in-process long commands (index refresh / maintain, embed,
      # lemma-enrich) -----------------------------------------------------------

      # The overlap table's verdict for a long command starting in THIS
      # process, over the live cards: the caller refuses with the verdict's
      # one line when it does not admit. A step of a detached run
      # (NABU_RUN_PARENT) does not count its own run as a rival.
      def self.admission(kind:, scope:, local_dir:)
        parent = parent_id
        live = cards(local_dir).live.reject { |card| card.id == parent }
        RunAdmission.decide(kind: kind, scope: scope, live: live)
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
      # exit 1. Whichever comes first wins; the other is a no-op. A step of
      # a detached run (NABU_RUN_PARENT) writes no card of its own: its
      # run's card is the record.
      class CommandCard
        def self.open(kind:, scope:, local_dir:, price_seconds: nil, price_note: nil,
                      warn: ->(line) { Kernel.warn(line) })
          parent = LongRuns.parent_id
          return new(nil, "#{kind} of #{scope}", id: parent) if parent

          recorder = RunCards::Recorder.new(cards: LongRuns.cards(local_dir), warn: warn)
          recorder.start!(kind: kind, scope: scope, pid: Process.pid, started_by: RunCards.started_by,
                          price_seconds: price_seconds, price_note: price_note)
          new(recorder, "#{kind} of #{scope}")
        end

        def initialize(recorder, subject, id: nil)
          @recorder = recorder
          @subject = subject
          @id = id
          @ended = recorder.nil?
        end

        def id = @recorder ? @recorder.id : @id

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
