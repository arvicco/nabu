# frozen_string_literal: true

# The `nabu runs` command family — the run cards (what is running on this
# box, and what ran) and the ledger run-row remedy. Lives under cli/ (the
# by-area layout; outside the derivation fingerprint).
module Nabu
  # `nabu runs`: the run cards under local/runs/ (Ops::RunCards — list,
  # show, --json; quasi-instant: the cards plus a pid probe each) and the
  # history ledger's run rows (close-stale, the remedy the health
  # stale-open-runs finding names).
  class RunsCLI < Thor
    namespace "runs"
    default_command :list

    # const: ended runs `nabu runs` lists without --all (live runs always show)
    RECENT = 20

    def self.exit_on_failure?
      true
    end

    desc "list", "What is running on this box, and what ran: the run cards (live first, then recent)"
    long_desc <<~HELP, wrap: false
      Reads the run cards under local/runs/ — one per long run: the trickle
      crawls and the rebuilds write them — and prints live runs first, then
      the most recent ended ones (#{RECENT}; --all for every card). A card's
      state is read, not trusted: one still "running" whose process is gone
      reads DIED (it ended without its finish write — killed, crashed,
      power lost); one whose declared heartbeat has gone silent reads
      STALLED. Nothing is written; no daemon is involved.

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
      live, ended = all.partition(&:live?)
      shown = options[:all] ? ended : ended.first(RECENT)
      return say(JSON.pretty_generate({ "dir" => cards.dir, "runs" => (live + shown).map(&:to_h) })) if options[:json]

      if all.empty?
        say "no run cards (#{cards.dir} holds none)"
        return
      end

      say "runs (#{cards.dir}): #{live.size} live, #{ended.size} ended"
      (live + shown).each { |card| say card_line(card) }
      say "  … #{ended.size - shown.size} older ended run(s) — --all lists them" if shown.size < ended.size
      say "  (#{cards.unreadable.size} unreadable card file(s) skipped)" if cards.unreadable.any?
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

      def card_line(card)
        format("  %<state>-9s %<kind>-8s %<scope>-24s pid %<pid>-7s %<when>s  by %<by>s  %<id>s",
               state: card.state, kind: card.kind, scope: card.scope, pid: card.pid, when: card_when(card),
               by: card.started_by, id: card.id)
      end

      # Live: since when, how long, the last heartbeat. Ended: when, how
      # long it ran, its exit status.
      def card_when(card)
        started = stamp(card.started_at)
        if card.live?
          "since #{started} (#{age(card.started_at)}), beat #{age(card.heartbeat_at)} ago"
        elsif card.finished_at
          "#{started}, ran #{span(card.finished_at - card.started_at)}, exit #{card.exit_status}"
        else
          "#{started}, last beat #{stamp(card.heartbeat_at)}"
        end
      end

      def card_detail(card)
        [["id", card.id], ["kind", card.kind], ["scope", card.scope], ["pid", card.pid],
         ["state", "#{card.state} (recorded #{card.recorded_state})"], ["started", stamp(card.started_at)],
         ["heartbeat", "#{stamp(card.heartbeat_at)}#{heartbeat_note(card)}"],
         ["finished", stamp(card.finished_at) || "—"], ["exit status", card.exit_status.nil? ? "—" : card.exit_status],
         ["price", price(card)], ["started by", card.started_by], ["log", card.log || "—"],
         ["result", card.result || "—"], ["card", card.path]]
      end

      def heartbeat_note(card)
        return " (no heartbeat declared — never reads stalled)" if card.heartbeat_every.nil?

        " (declared every #{span(card.heartbeat_every)}; stalled after " \
          "#{span(card.heartbeat_every * Nabu::Ops::RunCards::STALL_FACTOR)} of silence)"
      end

      def price(card)
        return "unpriced" if card.price_seconds.nil?

        "~#{Nabu::Eta.format_seconds(card.price_seconds)}#{" (#{card.price_note})" if card.price_note}"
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
