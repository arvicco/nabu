# frozen_string_literal: true

# The `nabu runs` command family — the run cards (what is running on this
# box, and what ran), the long-run control surface (start / stop / watch)
# and the ledger run-row remedy. Lives under cli/ (the by-area layout;
# outside the derivation fingerprint).
require_relative "../ops/long_runs"
require_relative "../ops/run_watch"
require_relative "../ops/run_roster"
require_relative "../ops/run_requests"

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
      live.each do |card|
        say card_line(card)
        say "      #{card.note}" if card.note # what a live run waits on (a crawl's recovery wait)
      end
      cardless.each { |slug, pid| say cardless_line(slug, pid) }
      if queued.any?
        say "  queued (start: nabu runs start ID; cancel: nabu runs stop ID):"
        queued.each do |card|
          say card_line(card)
          say "      #{card.note}" if card.note
        end
      end
      shown.each { |card| say card_line(card) }
      say "  … #{ended.size - shown.size} older ended run(s) — --all lists them" if shown.size < ended.size
      say "  (#{cards.unreadable.size} unreadable card file(s) skipped)" if cards.unreadable.any?
    end

    desc "start KIND SCOPE | start ID", "Start a detached long run (crawl, load, embed, lemma, reuse, maintain) " \
                                        "or a queued card"
    long_desc <<~HELP, wrap: false
      Detaches ONE long run from this terminal — it survives the session
      that started it — and records its run card (local/runs/):

        crawl SLUG       the trickle: a standing paced crawl of SLUG at its
                         declared pace (the same runner, checks, files and
                         messages as `rake "trickle:start[SLUG]"`). A crawl
                         that ends having added payloads loads them itself
                         when it was approved (started by the owner, or
                         under a written approval) and nothing else writes;
                         otherwise it leaves a QUEUED load card for SLUG,
                         the reason on the card.
        load SLUG        load what SLUG has fetched: `nabu sync SLUG
                         --parse-only`, then `nabu index refresh SLUG` when
                         the source's index policy is deferred.
        embed corpus     `nabu embed` (the embed-flagged sources); priced
                         over a cheap count of the unembedded passages.
        lemma LANGUAGE   `nabu lemma-enrich LANGUAGE`.
        reuse SCOPE      `nabu reuse build SCOPE`.
        maintain corpus  `nabu index maintain`.
        ID               start a queued card (a crawl's load follow-up).

      Each run is priced at start from the stage-timings ledger
      (unpriced, said plainly, when it holds no timing) and asks the
      overlap table with its own kind; its log sits beside its card.

      The owner — a command typed at a terminal — starts any of them. The
      loop (no terminal, or NABU_RUN_BY=loop) starts one only under an
      approval in force for exactly that kind and scope, when the run as
      priced and measured now fits inside what the approval has left; the
      runner then holds it to the approval's limits and stops it cleanly
      at one. Holding none, the loop's start files a numbered REQUEST
      instead — given --why "one line" and the limit it asks (--hours N,
      and for embed / lemma --passages, --bytes, --share PCT --of
      unembedded): the price computed now is recorded with it, nothing
      starts, and the owner answers `bin/nabu yes N` or `bin/nabu no N`.

      Examples:
        nabu runs start crawl wellcome
        nabu runs start load wellcome
        nabu runs start embed corpus
        nabu runs start 20261120T120000Z-load-wellcome-queued
        nabu runs start load wellcome --why "the crawl added 400 payloads" --hours 2
    HELP
    option :why, type: :string, banner: "TEXT", desc: "The loop's one line of reason, filed with its request"
    option :hours, type: :numeric, banner: "N", desc: "The loop's request: elapsed hours asked"
    option :passages, type: :numeric, banner: "N", desc: "The loop's request: passages asked (embed, lemma)"
    option :bytes, type: :numeric, banner: "N", desc: "The loop's request: store growth asked (embed, lemma, reuse)"
    option :share, type: :numeric, banner: "PCT", desc: "The loop's request: a percent of the whole named by --of"
    option :of, type: :string, banner: "WHOLE", desc: "The whole a --share is of (embed: unembedded)"
    def start(*args)
      control = long_run_control
      request = Nabu::Ops::LongRuns::Request.new(why: options[:why], limits: limits_option)
      case args
      in [ref]
        card = find_card(ref, "start")
        control.start_card!(card, request: request)
      in [kind, scope]
        control.start!(kind: kind, scope: scope, request: request)
      else
        raise Thor::Error, "runs start: name KIND SCOPE (#{Nabu::Ops::LongRuns::STARTABLE.join(', ')}) " \
                           "or the id of a queued run card"
      end
    rescue Nabu::Ops::LongRuns::Requested => e
      raise Thor::Error, "runs start: #{e.message}"
    rescue Nabu::Ops::LongRuns::Refused, Nabu::Ops::RunCards::Error, Nabu::Ops::RunApprovals::Refused,
           Nabu::Ops::RunApprovals::Error => e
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
                       run that should be live (`nabu runs reconcile
                       ID` closes it finished instead when its log
                       shows its last step DONE)

      A live embed / lemma / reuse / maintain run this runner started
      stops like a load. Runs started in a terminal (rebuild, index, a
      bare `nabu embed`…) are stopped where they run. A trickle without a
      run card stops with rake "trickle:stop[SLUG]".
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

    desc "reconcile ID", "Close a died load / command run whose log shows its last step DONE as finished"
    long_desc <<~HELP, wrap: false
      For a card that reads DIED (recorded running, its process gone
      without its finish write) of a load or an embed / lemma / reuse /
      maintain run: when the run's own log ends in the DONE line of its
      last step, the run completed and died before closing its card. The
      card is then closed finished, exit 0, at that DONE's time, its
      result line saying it was reconciled from the log and when. A log
      that does not show the run complete is refused — `nabu runs stop
      ID` closes the card as died instead. Writes only the card.

      Example:
        nabu runs reconcile 20261120T120000Z-load-wellcome-queued
    HELP
    def reconcile(ref)
      long_run_control.reconcile!(find_card(ref, "reconcile"))
    rescue Nabu::Ops::LongRuns::Refused, Nabu::Ops::RunCards::Error => e
      raise Thor::Error, "runs reconcile refused — #{e.message}"
    end

    desc "roster [SLUG]", "Every declared paced crawl: its state, held/remaining, approval and the command to act"
    long_desc <<~HELP, wrap: false
      One row per registered source whose adapter declares paced crawls,
      whether or not it ever ran on this box. The default is a table at a
      glance — the summary line, then one row per crawl, cut to the
      terminal width (100 columns when the output is no terminal):

        source · state · held · remaining · unloaded · approval · last event

      sorted running, stopped / died, never run / idle, suspended,
      complete, then by name. The state carries "!" when the last load or
      slice failed (a load that exited non-zero or died, a crash, an index
      slice left pending, a fatal stop); unloaded reads "0" when all is
      loaded and "—" when unmeasured; approval is the time left on one in
      force, "spent" or "none"; last event is its date and one word
      (yield, zero-yield, exhausted, loaded, failed, stopped, …).

      --detail prints two lines per crawl instead: live first, then
      stopped or died, then never run (or crawled only by sync / rail
      steps: idle), then complete or suspended. Each states:

        state       running (pid) / stopped, with the runner's own stop
                    reason / died (its pid gone without the SUMMARY line) /
                    complete (the crawl ledger marks every lane's cone
                    exhausted) / suspended by declaration, with the
                    declared reason / idle / never run
        held        held and remaining from the crawl ledger's last slice
                    (a running crawl's newer log line when it has one);
                    "unknown" when no slice is recorded — never a scan;
                    then "unloaded N" (payloads held now minus those held
                    when the last load began; "≤N" an upper bound) or
                    "all loaded" — but never "all loaded" over an index
                    slice that is not current: "loaded · index PENDING"
                    (a killed or crashed index step) or "index BEHIND"
                    (loaded rows not yet indexed), the command line then
                    naming the heal: `bin/nabu index refresh SLUG`
        approval    the owner's written crawl approval for the source, in
                    force or spent (`nabu runs approvals` details it)
        command     `bin/nabu runs start crawl SLUG` to start or resume;
                    when live, `bin/nabu runs stop ID`; for a complete or
                    suspended crawl, why no start applies; with an
                    unloaded backlog and no crawl running,
                    `bin/nabu runs start load SLUG`

      With SLUG: that source in full, lane by lane. Reads only (the
      trickle state files, the crawl ledgers, the run cards, the
      approvals and the run ledger's last load); `rake trickle:status`
      prints the same table.

      Examples:
        nabu runs roster
        nabu runs roster --detail
        nabu runs roster wellcome
        nabu runs roster --json
    HELP
    option :json, type: :boolean, default: false, desc: "Machine-readable output (one object per source)"
    option :detail, type: :boolean, default: false,
                    desc: "Two lines per crawl (the command to act, the reason, the last event) instead of the table"
    def roster(slug = nil)
      config = Nabu::Config.load
      alive = self.class.control_seams.fetch(:alive) { Nabu::ProcessProbe.method(:alive?) }
      index = Nabu::Ops::RunRoster.index_reader(fulltext_path: config.fulltext_path, catalog_path: config.catalog_path)
      documents = Nabu::Ops::RunRoster.documents_reader(catalog_path: config.catalog_path)
      roster = Nabu::Ops::RunRoster.new(registry: Nabu::SourceRegistry.load(config.sources_path),
                                        canonical_dir: config.canonical_dir, local_dir: config.local_dir, alive: alive,
                                        ledger: Nabu::Ops::LoadBacklog.ledger(config.history_path),
                                        index_state: index, documents: documents)
      return roster_all(roster) if slug.nil?

      row = roster.row(slug) or
        raise Thor::Error, "runs roster: #{slug} is no paced-crawl source (the roster: #{roster.slugs.join(', ')})"
      say(options[:json] ? JSON.pretty_generate(row.to_json_h) : Nabu::Ops::RunRoster.detail(row))
    end

    desc "blocks [SLUG]", "Past crawl slices proven to have met a whole-site block, and the refusals they left ledgered"
    long_desc <<~HELP, wrap: false
      A crawl never asks a ledgered refusal again. Since the block rule
      (architecture §19), a slice whose held-id re-probe is refused hands
      its refusals back; a slice written before the rule left them in the
      ledger. This lists those slices, from this box's own evidence: every
      `SLICE … [upstream-refusing]` block in local/trickle/<slug>.log and
      each lane's persisted last slice (a sync's earlier slice reports went
      to its terminal only). A slice is listed when its re-probe was
      refused and its report does not say the refusals were handed back;
      under it, the ids still ledgered in the span its frontier crossed —
      UNPROVEN when the span holds more than the slice refused.

      It only reads: nothing is written, nothing is asked upstream. Handing
      a proven block's refusals back is a separate, deliberate release
      (PacedCrawl::Release declared on the lane).

      Examples:
        nabu runs blocks
        nabu runs blocks ndl-kotenseki --json
    HELP
    option :json, type: :boolean, default: false, desc: "Machine-readable output (one object per slice)"
    def blocks(slug = nil)
      require_relative "../ops/block_review"
      config = Nabu::Config.load
      review = Nabu::Ops::BlockReview.new(registry: Nabu::SourceRegistry.load(config.sources_path),
                                          canonical_dir: config.canonical_dir, local_dir: config.local_dir)
      findings = review.findings(slug)
      say(options[:json] ? JSON.pretty_generate(findings.map(&:to_json_h)) : Nabu::Ops::BlockReview.render(findings))
    rescue Nabu::Ops::BlockReview::Unknown => e
      raise Thor::Error, "runs blocks: #{e.message}"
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

    desc "changed", "The run cards whose state changed since a marker (a session's turn-start read)"
    long_desc <<~HELP, wrap: false
      One line per run card whose state changed — in the `runs watch`
      voice (STARTED/RUNNING, FINISHED with exit status and result line,
      STOPPED, QUEUED, DIED, STALLED, OVERRUN…):

        (no flag)       since the marker the last `--mark` stored: every
                        card new since then or whose read state moved
                        (a died or stalled run included); with no marker
                        yet, every live or queued run
        --since TIME    cards with an event (queued / started / finished)
                        after TIME (ISO 8601, UTC), plus every run that
                        should be live but reads died, stalled or overrun
        --since ID      the same, after that card's own latest event

      Read-only, except --mark: after printing, store the marker (now,
      and every card's state) for the next read — in local/runs/.

      Examples:
        nabu runs changed
        nabu runs changed --mark
        nabu runs changed --since 2026-11-29T00:00:00Z
    HELP
    option :since, type: :string, banner: "ID|TIME", desc: "Changes after a card's latest event or an ISO time"
    option :mark, type: :boolean, default: false, desc: "Store the marker (now) after reading"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def changed
      cards = run_cards
      watcher = Nabu::Ops::RunWatch.new(cards: cards)
      since, label = changed_since(cards, options[:since])
      mark = since ? nil : cards.read_mark
      label ||= mark ? "the marker of #{stamp(mark.at)}" : "no marker yet — every live or queued run"
      changes = watcher.changed(since: since, mark: mark)
      if options[:json]
        say JSON.pretty_generate({ "since" => label, "runs" => changes.map(&:to_h) })
      else
        say "runs changed since #{label}: #{changes.size}"
        changes.each { |card| say "  #{watcher.describe(card)}" }
      end
      return unless options[:mark]

      cards.write_mark!(states: cards.all.to_h { |card| [card.id, card.state] })
      say "marked: the next `nabu runs changed` reads from now" unless options[:json]
    rescue Nabu::Ops::RunCards::Error => e
      raise Thor::Error, "runs changed: #{e.message}"
    end

    desc "approve KIND SCOPE", "The owner's approval nobody requested: a long run the loop may start (and restart) " \
                               "within limits"
    long_desc <<~HELP, wrap: false
      The owner's approval of a run nobody requested — the answer to a
      request is `bin/nabu yes N` — written under
      local/config/run_approvals/ with its number: the loop may then
      `nabu runs start KIND SCOPE` — and start it again if it died — for
      exactly that kind and scope, never wider. Its limits are checked by
      the runner, never left to the starter: a run under the approval is
      refused when what it has left cannot fit the run as priced at start,
      and stops itself cleanly when it reaches a limit; every run under the
      approval counts against the same limits, so restarts never add up to
      more than was approved. A larger scope or a higher limit needs a new
      approval. It closes by itself when a limit is spent or the job it
      was for finishes — unless --standing.

      Limits (at least one; when several bind the same meter the tighter
      one wins):
        --hours N           elapsed hours across all runs under it (every kind)
        --passages N        passages processed (embed, lemma — the command's own --limit)
        --bytes N           growth of the kind's store (embed, lemma, reuse)
        --share PCT --of W  PCT percent of a measured whole W — embed: unembedded
                            (the cheap count, measured when the first run starts
                            and frozen there); a share is not an overrun
                            tolerance over a price

      --words records the owner's words verbatim. The price the run
      announces now is recorded beside them. Owner-only: refused without a
      terminal (and with NABU_RUN_BY=loop).

      Examples:
        nabu runs approve embed corpus --hours 10 --share 10 --of unembedded --words "embed a tenth, ten hours at most"
        nabu runs approve crawl wellcome --hours 240 --standing --words "keep the wellcome trickle going"
    HELP
    option :hours, type: :numeric, banner: "N", desc: "Elapsed hours across every run under the approval"
    option :passages, type: :numeric, banner: "N", desc: "Passages processed (embed, lemma)"
    option :bytes, type: :numeric, banner: "N", desc: "Bytes the kind's store may grow (embed, lemma, reuse)"
    option :share, type: :numeric, banner: "PCT", desc: "A percent of the whole named by --of"
    option :of, type: :string, banner: "WHOLE", desc: "The whole a --share is of (embed: unembedded)"
    option :words, type: :string, required: true, banner: "TEXT", desc: "The owner's words, recorded verbatim"
    option :standing, type: :boolean, default: false, desc: "Do not close when the job it is for finishes"
    def approve(kind, scope)
      raise Thor::Error, "runs approve refused — --of names the whole of a --share" if options[:of] && !options[:share]

      long_run_control.approve!(kind: kind, scope: scope, limits: limits_option, words: options[:words],
                                standing: options[:standing])
    rescue Nabu::Ops::LongRuns::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "runs approve refused — #{e.message}"
    end

    desc "approvals", "Every run request and approval in detail: limits, what their runs used, what is left"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def approvals
      gateway = run_approvals
      list = gateway.all
      return say(JSON.pretty_generate(list.map { |approval| approval_json(gateway, approval) })) if options[:json]
      return say("no run approvals (#{gateway.dir} holds none)") if list.empty?

      counts = Nabu::Ops::RunApprovals::STATES.map { |state| "#{list.count { |a| a.state == state }} #{state}" }
      say "run approvals (#{gateway.dir}): #{counts.join(', ')}"
      list.each { |approval| approval_lines(gateway, approval).each { |line| say line } }
    rescue Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "runs approvals: #{e.message}"
    end

    desc "requests", "The one list: waiting for the owner's answer · in force (used, left) · closed since last look"
    long_desc <<~HELP, wrap: false
      Every run request and approval, by number, under three headings:

        waiting for the owner's answer   the loop's requests (kind, scope,
                                         the limit asked, the price when
                                         asked, its reason) — answer with
                                         `bin/nabu yes N` / `bin/nabu no N`
        in force                         what their runs used and what is
                                         left; standing ones marked
        closed since the owner last      refused, spent, finished, handed
        looked                           back, cancelled or revoked since
                                         the read marker

      Each record says where it came from: the loop or the owner, at a
      terminal or not, and the date. `rake boards:desk` prints the same
      list. Reads only, except --mark: after printing, store the read
      marker (now) — the owner's look, so owner-only (at a terminal).

      --closable is the carry-over report: the approvals in force the
      closing rule would close now — a limit spent, or the job finished
      (a crawl whose cone the roster reads complete; a load whose last run
      ended succeeded with no backlog left; an embed / lemma / reuse /
      maintain whose last run ended succeeded) — standing ones never for a
      finished job. It closes NOTHING: the owner closes one with `bin/nabu
      no N`, the loop hands one back with `bin/nabu runs release N`.

      Examples:
        nabu runs requests
        nabu runs requests --mark
        nabu runs requests --closable
        nabu runs requests --json
    HELP
    option :mark, type: :boolean, default: false, desc: "Store the owner's read marker (now) after printing"
    option :closable, type: :boolean, default: false,
                      desc: "Which approvals in force the closing rule would close now (closes nothing)"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def requests
      gateway = run_approvals
      return closable_report(gateway) if options[:closable]

      report = Nabu::Ops::RunRequests.new(approvals: gateway)
      listing = report.listing
      if options[:json]
        body = Nabu::Ops::RunRequests::HEADINGS.keys.to_h do |key|
          [key.to_s, listing.public_send(key).map { |record| report.to_json_h(record) }]
        end
        say JSON.pretty_generate(body.merge("mark" => Nabu::Ops::RunCards.iso(listing.mark)))
      else
        say "run requests and approvals (#{gateway.dir})"
        report.lines(listing).each { |line| say line }
      end
      mark_requests!(gateway) if options[:mark]
    rescue Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "runs requests: #{e.message}"
    end

    desc "release N", "Hand an approval in force back (the loop may: it only reduces)"
    long_desc <<~HELP, wrap: false
      Closes approval N ("handed back"): the loop's next start under it
      needs a new request, and a live run under it stops at its next
      progress check (within a minute). Anyone may hand one back — it can
      only reduce what the loop may do; widening one is a new request.

      Example:
        nabu runs release 4
    HELP
    def release(ref)
      record = run_approvals.release!(ref, started_by: Nabu::Ops::RunCards.started_by,
                                           terminal: Nabu::Ops::RunCards.at_terminal?)
      say "Handed back approval #{record.number}: the loop may no longer start #{record.kind} #{record.scope} under " \
          "it; a live run under it stops at its next progress check."
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "runs release refused — #{e.message}"
    end

    desc "revoke ID", "Revoke a run approval nobody requested (owner-only; `bin/nabu no N` is the same for any)"
    long_desc <<~HELP, wrap: false
      Marks the approval revoked (its file and its run history stay). The
      loop's next start under it is refused, and a live run under it stops
      at its next progress check (within a minute). ID is its number or
      its id. Owner-only: refused without a terminal (and with
      NABU_RUN_BY=loop).
    HELP
    def revoke(ref)
      gateway = run_approvals
      id = gateway.revoke!(ref, started_by: Nabu::Ops::RunCards.started_by)
      approval = gateway.find(id)
      say "revoked #{id} (#{approval.kind} #{approval.scope}) — the loop may no longer start it; a live run under " \
          "it stops at its next progress check"
    rescue Nabu::Ops::RunApprovals::Refused, Nabu::Ops::RunApprovals::Error => e
      raise Thor::Error, "runs revoke refused — #{e.message}"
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

      def roster_all(roster)
        return say(JSON.pretty_generate(roster.rows.map(&:to_json_h))) if options[:json]
        return say(Nabu::Ops::RunRoster.render(roster.rows)) if options[:detail]

        say(Nabu::Ops::RunRoster.table(roster.rows, width: Nabu::Ops::RunRoster::Table.width))
      end

      def find_card(ref, verb)
        run_cards.find(ref) or raise Thor::Error, "runs #{verb}: no run card matches #{ref.inspect}"
      end

      def run_approvals
        alive = self.class.control_seams.fetch(:alive) { Nabu::ProcessProbe.method(:alive?) }
        Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(Nabu::Config.load.local_dir), alive: alive)
      end

      # [Time or nil, label or nil] for `runs changed --since`.
      def changed_since(cards, ref)
        return [nil, nil] if ref.nil?

        at = begin
          Time.iso8601(ref).utc
        rescue ArgumentError
          nil
        end
        return [at, stamp(at)] if at

        card = cards.find(ref) or raise Thor::Error, "runs changed: --since names neither a time nor a run card " \
                                                     "(#{ref.inspect})"
        [card.changed_at, "#{card.id}'s last event (#{stamp(card.changed_at)})"]
      end

      # The limits the options give (the approve / start / yes forms).
      def limits_option
        Nabu::Ops::RunApprovals::Limits.new(hours: options[:hours], passages: options[:passages],
                                            bytes: options[:bytes], share_percent: options[:share],
                                            share_of: options[:of])
      end

      def mark_requests!(gateway)
        unless Nabu::Ops::RunCards.started_by == "owner"
          raise Thor::Error, "runs requests --mark refused — the marker is the owner's look: " \
                             "#{Nabu::Ops::RunApprovals::OWNER_ONLY}"
        end

        gateway.mark_read!
        say "marked: \"closed since the owner last looked\" reads from now" unless options[:json]
      end

      # The carry-over report (RunRequests#closable): what the closing
      # rule would close now — nothing is closed.
      def closable_report(gateway)
        config = Nabu::Config.load
        registry = Nabu::SourceRegistry.load(config.sources_path)
        roster = nil
        complete = lambda do |_kind, scope|
          roster ||= Nabu::Ops::RunRoster.new(registry: registry, canonical_dir: config.canonical_dir,
                                              local_dir: config.local_dir)
          roster.row(scope)&.state == "complete"
        end
        backlog = ->(slug) { registry[slug] && Nabu::Ops::LongRuns.unloaded_backlog(config, registry, slug) }
        report = Nabu::Ops::RunRequests.new(approvals: gateway, cards: run_cards, complete: complete, backlog: backlog)
        items = report.closable
        if options[:json]
          body = items.map { |item| report.to_json_h(item.record).merge("would_close" => item.reason) }
          return say(JSON.pretty_generate(body))
        end

        in_force = gateway.all.count(&:in_force?)
        say "the closing rule would close #{items.size} of #{in_force} approval(s) in force — this report closes " \
            "nothing:"
        items.each do |item|
          record = item.record
          carried = record.carried? ? " (carried over, approved #{record.approved_on})" : ""
          say "  #{record.number}  #{record.kind} #{record.scope}#{carried} — #{item.reason}"
        end
        say "to close one: bin/nabu no N (the owner, at a terminal) or bin/nabu runs release N (the loop)" if
          items.any?
      end

      def approval_lines(gateway, approval)
        state = case approval.state
                when "in force" then "in force#{', standing' if approval.standing?}"
                when "waiting" then "WAITING for the owner's answer"
                else "#{approval.state.upcase} #{approval.ended_at&.strftime('%Y-%m-%d')}"
                end
        made = approval.approved_at ? "approved #{approval.approved_on}" : "asked #{stamp(approval.requested_at)}"
        lines = ["  #{approval.number}  #{approval.id}  #{approval.kind} #{approval.scope}  #{state} — #{made}"]
        lines << "    limits: up to #{approval.limits.render}#{whole_note(approval)}"
        left = gateway.remaining(approval)
        used = gateway.consumed(approval)
        # Used is shown on the meters the approval limits (left non-nil).
        used = used.with(seconds: left.seconds && used.seconds, passages: left.passages && used.passages,
                         bytes: left.bytes && used.bytes)
        lines << "    used: #{budget_line(used)}; left: #{budget_line(left)}"
        lines << "    price at approval: #{price_line(approval)}"
        lines << "    words: #{approval.words.inspect}" if approval.words
        lines << "    asked by the loop: #{approval.why.inspect}" if approval.why
        lines << "    from: #{approval.origin&.describe}#{' (carried over from the first format)' if approval.carried?}"
        runs = approval.runs.map { |entry| "#{entry.id} (#{entry.ending || 'live or unsettled'})" }
        lines << "    runs: #{runs.empty? ? 'none yet' : runs.join(', ')}"
        lines
      end

      def whole_note(approval)
        whole = approval.whole
        return "" unless approval.limits.share?
        return " (the whole is measured when the first run starts)" unless whole

        " (#{whole.name} measured #{Nabu::Eta.commas(whole.value)} on #{stamp(whole.measured_at)} — " \
          "passages limit #{Nabu::Eta.commas(approval.passage_limit)})"
      end

      def budget_line(budget)
        parts = []
        parts << "#{span([budget.seconds, 0].max)} elapsed" if budget.seconds
        parts << "#{Nabu::Eta.commas([budget.passages, 0].max)} passages" if budget.passages
        parts << "#{Nabu::Eta.commas([budget.bytes, 0].max)} bytes" if budget.bytes
        parts.empty? ? "—" : parts.join(", ")
      end

      def price_line(approval)
        return approval.price_note.to_s if approval.price_seconds.nil?

        "~#{span(approval.price_seconds)}#{" (#{approval.price_note})" if approval.price_note}"
      end

      def approval_json(gateway, approval)
        { "id" => approval.id, "number" => approval.number, "state" => approval.state, "kind" => approval.kind,
          "scope" => approval.scope, "standing" => approval.standing?,
          "limits" => approval.limits.to_h, "price_seconds" => approval.price_seconds,
          "price_note" => approval.price_note, "words" => approval.words,
          "approved_at" => Nabu::Ops::RunCards.iso(approval.approved_at),
          "revoked_at" => Nabu::Ops::RunCards.iso(approval.revoked_at),
          "whole" => approval.whole&.then { |w| { "name" => w.name, "value" => w.value } },
          "consumed" => gateway.consumed(approval).to_h, "remaining" => gateway.remaining(approval).to_h,
          "runs" => approval.runs.map { |entry| { "id" => entry.id, "ending" => entry.ending } },
          "path" => approval.path }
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
         ["price", price(card)], ["started by", card.started_by || "—"],
         ["approval", card.approval || "—"], *(card.note ? [["note", card.note]] : []), ["log", card.log || "—"],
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
