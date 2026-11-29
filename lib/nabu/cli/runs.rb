# frozen_string_literal: true

# The `nabu runs` command family — the run cards (what is running on this
# box, and what ran), the long-run control surface (start / stop / watch)
# and the ledger run-row remedy. Lives under cli/ (the by-area layout;
# outside the derivation fingerprint).
require_relative "../ops/long_runs"
require_relative "../ops/run_watch"

module Nabu
  # `nabu runs`: the run cards under local/runs/ (Ops::RunCards — list,
  # show, --json; quasi-instant: the cards plus a pid probe each), the
  # detached long runs (Ops::LongRuns — start, stop) and the history
  # ledger's run rows (close-stale, the remedy the health stale-open-runs
  # finding names).
  class RunsCLI < Thor
    namespace "runs"
    default_command :list

    # const: ended runs `nabu runs` lists without --all (live and queued runs always show)
    RECENT = 20

    class << self
      # The suite's seams into Ops::LongRuns::Control (spawner, alive,
      # sleeper, signal): never a real detached child in a test.
      attr_writer :control_seams

      def control_seams = @control_seams || {}
    end

    def self.exit_on_failure?
      true
    end

    desc "list", "What is running on this box, what waits, and what ran: the run cards"
    long_desc <<~HELP, wrap: false
      Reads the run cards under local/runs/ — one per long run: the trickle
      crawls, the loads, the rebuilds, index refresh / maintain, embed and
      lemma-enrich write them — and prints live runs first, then QUEUED
      ones (written down for the owner to start: `nabu runs start ID`),
      then the most recent ended ones (#{RECENT}; --all for every card). A
      card's state is read, not trusted: one still "running" whose process
      is gone reads DIED (it ended without its finish write — killed,
      crashed, power lost); one whose declared heartbeat has gone silent
      reads STALLED; one past #{Nabu::Ops::RunCards::OVERRUN_FACTOR}x its announced price reads OVERRUN. A
      live trickle started before run cards existed is named on its own
      line. Nothing is written; no daemon is involved.

      Examples:
        nabu runs
        nabu runs --all
        nabu runs --json
        nabu runs show 20261120T120000Z-crawl-wellcome
    HELP
    option :all, type: :boolean, default: false, desc: "Every ended run, not only the #{RECENT} most recent"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def list
      cards = run_cards
      all = cards.all
      live = all.select(&:live?)
      queued = all.select(&:queued?)
      ended = all - live - queued
      shown = options[:all] ? ended : ended.first(RECENT)
      cardless = cardless_trickles(live)
      return say(JSON.pretty_generate(list_json(cards, live + queued + shown, cardless))) if options[:json]

      if all.empty? && cardless.empty?
        say "no run cards (#{cards.dir} holds none)"
        return
      end

      say "runs (#{cards.dir}): #{live.size} live, #{queued.size} queued, #{ended.size} ended"
      live.each { |card| say card_line(card) }
      cardless.each { |slug, pid| say cardless_line(slug, pid) }
      if queued.any?
        say "  queued (start: nabu runs start ID; cancel: nabu runs stop ID):"
        queued.each { |card| say card_line(card) }
      end
      shown.each { |card| say card_line(card) }
      say "  … #{ended.size - shown.size} older ended run(s) — --all lists them" if shown.size < ended.size
      say "  (#{cards.unreadable.size} unreadable card file(s) skipped)" if cards.unreadable.any?
    end

    desc "start KIND SCOPE | start ID", "Start a detached long run (crawl or load of a source), or a queued card"
    long_desc <<~HELP, wrap: false
      Detaches ONE long run from this terminal — it survives the session
      that started it — and records its run card (local/runs/):

        crawl SLUG  the trickle: a standing paced crawl of SLUG at its
                    declared pace (the same runner, checks, files and
                    messages as `rake "trickle:start[SLUG]"`). A crawl that
                    ends having added payloads writes a QUEUED load card
                    for SLUG — it never starts the load itself.
        load SLUG   load what SLUG has fetched: `nabu sync SLUG
                    --parse-only`, then `nabu index refresh SLUG` when the
                    source's index policy is deferred. Priced at start
                    from the stage-timings ledger (unpriced when it holds
                    no load timing); its log sits beside its card.
        ID          start a queued card (a crawl's load follow-up).

      Every start asks the overlap table (a load refuses beside a live
      rebuild). Long runs are started by the owner: with NABU_RUN_BY=loop
      it refuses.

      Examples:
        nabu runs start crawl wellcome
        nabu runs start load wellcome
        nabu runs start 20261120T120000Z-load-wellcome-queued
    HELP
    def start(*args)
      control = long_run_control
      case args
      in [ref]
        card = find_card(ref, "start")
        control.start_card!(card)
      in [kind, scope]
        control.start!(kind: kind, scope: scope)
      else
        raise Thor::Error, "runs start: name KIND SCOPE (#{Nabu::Ops::LongRuns::STARTABLE.join(', ')}) " \
                           "or the id of a queued run card"
      end
    rescue Nabu::Ops::LongRuns::Refused, Nabu::Ops::RunCards::Error => e
      raise Thor::Error, "runs start refused — #{e.message}"
    end

    desc "stop ID", "Stop a live long run, cancel a queued one, or close one that died"
    long_desc <<~HELP, wrap: false
      By the run card's id (or a unique prefix):

        a live crawl   the trickle's stop (its flag: the request in flight
                       finishes, then the SUMMARY line); the card reads
                       STOPPING until the runner exits
        a live load    SIGINT to the load's process group — the step in
                       flight is interrupted (a re-run is the resume); the
                       card reads STOPPING, then stopped
        a queued card  cancelled (it never started)
        a died card    closed (recorded died), so it stops counting as a
                       run that should be live

      Other kinds (rebuild, index, embed…) are stopped where they run.
      A trickle without a run card stops with rake "trickle:stop[SLUG]".
    HELP
    option :wait, type: :numeric, banner: "SECONDS",
                  desc: "How long to wait for the run to exit (default: crawl " \
                        "#{Nabu::Ops::Trickle::Control::DEFAULT_STOP_WAIT}, load #{Nabu::Ops::LongRuns::STOP_WAIT})"
    def stop(ref)
      card = find_card(ref, "stop")
      waits = options[:wait] ? { wait: options[:wait].to_f } : {}
      long_run_control.stop!(card, **waits)
    rescue Nabu::Ops::LongRuns::Refused, Nabu::Ops::RunCards::Error => e
      raise Thor::Error, "runs stop: #{e.message}"
    end

    desc "show ID", "One run card in full (ID or a unique prefix of it)"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def show(ref)
      card = run_cards.find(ref) or raise Thor::Error, "runs show: no run card matches #{ref.inspect}"
      return say(JSON.pretty_generate(card.to_h)) if options[:json]

      card_detail(card).each { |label, value| say format("%-13<l>s %<v>s", l: "#{label}:", v: value) }
    rescue Nabu::Ops::RunCards::Error => e
      raise Thor::Error, "runs show: #{e.message}"
    end

    desc "watch", "Poll the run cards; one line whenever a run's state changes"
    long_desc <<~HELP, wrap: false
      An outside watcher over the run cards: the first poll prints one
      line per live or queued run, later polls one line per change —
      STARTED, FINISHED (exit status and result line), STOPPED, CANCELLED,
      QUEUED, STOPPING, DIED, STALLED, OVERRUN (past #{Nabu::Ops::RunCards::OVERRUN_FACTOR}x its announced
      price). It reads only: it never signals, restarts or writes
      anything. Ctrl-C ends it.

      --once polls once and exits non-zero when any run that should be
      live reads died, stalled or overrun (a cron- or hook-friendly
      check). `nabu runs stop ID` closes a died card, so it stops
      counting.

      Examples:
        nabu runs watch
        nabu runs watch --interval 300
        nabu runs watch --once
    HELP
    option :interval, type: :numeric, default: 60, banner: "SECONDS", desc: "Seconds between polls"
    option :once, type: :boolean, default: false,
                  desc: "Poll once; exit non-zero when a live run reads died/stalled/overrun"
    def watch
      watcher = Nabu::Ops::RunWatch.new(cards: run_cards)
      loop do
        watcher.poll.each { |line| say line }
        break if options[:once]

        sleep([options[:interval].to_f, 1].max)
      end
      alarms = watcher.alarms
      return if alarms.empty?

      raise Thor::Error, "runs watch: #{alarms.size} run(s) need attention — " \
                         "#{alarms.map { |card| "#{card.kind} of #{card.scope} reads #{card.state}" }.join('; ')}"
    rescue Interrupt
      nil
    end

    desc "close-stale", "Close run rows still \"running\" past the stale threshold as \"abandoned\""
    long_desc <<~HELP, wrap: false
      A run row closes at operation end; a process that dies first (killed,
      crashed, slept through) leaves it "running" forever, and `nabu health`
      reports every such row older than the stale threshold
      (#{Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS / 3_600} h after start). This closes exactly those rows
      "abandoned" — finished_at stamped, the reason in notes — through the
      run gateway, and prints each one (slug, kind, started_at). Rows inside
      the threshold (a live operation) and closed rows are never touched.
      The row is history: whatever the dead run left in the catalog is
      judged by the per-source checks, and a later run of the source
      supersedes it. --dry-run lists the rows and writes nothing.
    HELP
    option :dry_run, type: :boolean, default: false, desc: "List the stale rows; write nothing"
    def close_stale
      config = Nabu::Config.load
      unless File.exist?(config.history_path)
        say "no ledger at #{config.history_path} — no run rows to close"
        return
      end

      # --dry-run reads the ledger as it stands — never migrates it (a
      # migrated ledger is unreadable to an older checkout's migrator); the
      # write path migrates first, since "abandoned" needs the widened CHECK.
      ledger = options[:dry_run] ? read_ledger(config) : Nabu::Store::Ledger.open!(config.history_path)
      cutoff = Time.now - Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS
      rows = if options[:dry_run]
               ledger ? Nabu::Store::RunRecorder.stale(before: cutoff) : []
             else
               Nabu::Store::RunRecorder.close_stale(before: cutoff)
             end
      report_stale(rows)
    ensure
      ledger&.disconnect
    end

    no_commands do
      def run_cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(Nabu::Config.load.local_dir))

      def long_run_control
        config = Nabu::Config.load
        Nabu::Ops::LongRuns::Control.new(config: config, registry: Nabu::SourceRegistry.load(config.sources_path),
                                         cards: run_cards, out: $stdout, **self.class.control_seams)
      end

      def find_card(ref, verb)
        run_cards.find(ref) or raise Thor::Error, "runs #{verb}: no run card matches #{ref.inspect}"
      end

      def cardless_trickles(live)
        alive = self.class.control_seams.fetch(:alive) { Nabu::ProcessProbe.method(:alive?) }
        dir = File.join(Nabu::Config.load.local_dir, Nabu::Ops::Trickle::DIRNAME)
        Nabu::Ops::LongRuns.cardless_trickles(trickle_dir: dir, live: live, alive: alive)
      end

      def cardless_line(slug, pid)
        format("  %<state>-9s %<kind>-8s %<scope>-24s pid %<pid>-7s no run card (started before run cards) — " \
               "stop: bundle exec rake \"trickle:stop[%<scope>s]\"",
               state: "running", kind: "crawl", scope: slug, pid: pid)
      end

      def list_json(cards, shown, cardless)
        { "dir" => cards.dir, "runs" => shown.map(&:to_h),
          "cardless_trickles" => cardless.map { |slug, pid| { "scope" => slug, "pid" => pid } } }
      end

      def card_line(card)
        format("  %<state>-9s %<kind>-8s %<scope>-24s pid %<pid>-7s %<when>s  by %<by>s  %<id>s",
               state: card.state, kind: card.kind, scope: card.scope, pid: card.pid || "—", when: card_when(card),
               by: card.started_by || "—", id: card.id)
      end

      # Live: since when, how long, the last heartbeat. Queued: since when,
      # and what queued it. Ended: when, how long it ran, its exit status.
      def card_when(card)
        started = stamp(card.started_at)
        if card.queued?
          "queued #{stamp(card.queued_at)} (#{age(card.queued_at)} ago) by #{card.queued_by}"
        elsif card.started_at.nil?
          "never started, #{card.state} #{stamp(card.finished_at)}"
        elsif card.live?
          "since #{started} (#{age(card.started_at)}), beat #{age(card.heartbeat_at)} ago"
        elsif card.finished_at
          "#{started}, ran #{span(card.finished_at - card.started_at)}, exit #{card.exit_status}"
        else
          "#{started}, last beat #{stamp(card.heartbeat_at)}"
        end
      end

      def card_detail(card)
        queued = card.queued_at ? [["queued", "#{stamp(card.queued_at)} by #{card.queued_by}"]] : []
        [["id", card.id], ["kind", card.kind], ["scope", card.scope], ["pid", card.pid || "—"],
         ["state", "#{card.state} (recorded #{card.recorded_state})"], *queued,
         ["started", stamp(card.started_at) || "—"],
         ["heartbeat", "#{stamp(card.heartbeat_at)}#{heartbeat_note(card)}"],
         ["finished", stamp(card.finished_at) || "—"], ["exit status", card.exit_status.nil? ? "—" : card.exit_status],
         ["price", price(card)], ["started by", card.started_by || "—"], ["log", card.log || "—"],
         ["result", card.result || "—"], ["card", card.path]]
      end

      def heartbeat_note(card)
        return " (no heartbeat declared — never reads stalled)" if card.heartbeat_every.nil?

        " (declared every #{span(card.heartbeat_every)}; stalled after " \
          "#{span(card.heartbeat_every * Nabu::Ops::RunCards::STALL_FACTOR)} of silence)"
      end

      def price(card)
        if card.price_seconds.nil?
          return card.price_note.to_s.start_with?("unpriced") ? card.price_note : "unpriced (never reads overrun)"
        end

        "~#{Nabu::Eta.format_seconds(card.price_seconds)}#{" (#{card.price_note})" if card.price_note}; " \
          "overrun after #{span(card.price_seconds * Nabu::Ops::RunCards::OVERRUN_FACTOR)}"
      end

      def stamp(time) = time&.utc&.strftime("%Y-%m-%d %H:%M UTC")

      def age(time) = time ? span([Time.now - time, 0].max) : "—"

      def span(seconds) = Nabu::Eta.format_seconds(seconds)

      def read_ledger(config)
        db = Nabu::Store::Ledger.connect(config.history_path)
        return Nabu::Store::Ledger.setup!(db) if db.table_exists?(:runs)

        db.disconnect
        nil
      end

      def report_stale(rows)
        if rows.empty?
          say "no stale run rows (none still \"running\" " \
              "#{Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS / 3_600} h+ after start)"
          return
        end

        noun = "stale run row#{'s' unless rows.size == 1}"
        say options[:dry_run] ? "would close #{rows.size} #{noun}" : "closed #{rows.size} #{noun} \"abandoned\""
        rows.each do |row|
          say format("  %<slug>-28s %<kind>-8s %<at>s", slug: row.source_slug, kind: row.kind,
                                                        at: row.started_at.strftime("%Y-%m-%d %H:%M"))
        end
        say "dry run — nothing written" if options[:dry_run]
      end
    end
  end
end
