# frozen_string_literal: true

# The `nabu runs` command family — the run cards (what is running on this
# box, and what ran), the long-run control surface (start / stop / watch)
# and the ledger run-row remedy. Lives under cli/ (the by-area layout;
# outside the derivation fingerprint).
require_relative "../ops/long_runs"
require_relative "../ops/run_watch"
require_relative "../ops/run_roster"
require_relative "../ops/library_processes"
require_relative "requests"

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

      # The suite's seam into `runs others`: → the ps listing's text.
      attr_writer :ps_seam

      def ps_seam = @ps_seam || -> { Nabu::Ops::LibraryProcesses.ps_text }
    end

    # const: the exit status of `runs others` when another library process runs
    OTHERS_FOUND = 3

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

    desc "others", "Every other process on this box that writes or holds the library; exit 3 when any runs"
    long_desc <<~HELP, wrap: false
      Looks at the box's process list (ps) for every OTHER process that
      writes or holds the library — nabu sync / ingest, rebuild, index
      refresh / maintain, embed, backup, the lect writers (apply-rules,
      infer-dates, …), lemma-enrich, reuse build, rake builders:*, a paced
      crawl, a run the run register detached — whether or not it was
      started through the register. One line each: pid, start time (UTC),
      the terminal it runs from, what it is and its command line; a run
      card naming its pid is named too. Readers (search, show, the server,
      the assistant tools), --dry-run and --help runs are left out.

      Read-only. Exit status 0 when none runs, #{OTHERS_FOUND} when at least one does,
      so a script can stop on it before it cuts a branch, merges or starts
      a live step.

      Examples:
        nabu runs others
        nabu runs others --json
    HELP
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def others
      holders = Nabu::Ops::LibraryProcesses.find(self.class.ps_seam.call)
      alive = self.class.control_seams.fetch(:alive) { Nabu::ProcessProbe.method(:alive?) }
      cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(Nabu::Config.load.local_dir), alive: alive)
      by_pid = cards.live.to_h { |card| [card.pid, card.id] }
      if options[:json]
        say JSON.pretty_generate(holders.map { |h| Nabu::Ops::LibraryProcesses.to_json_h(h, card: by_pid[h.pid]) })
      elsif holders.empty?
        say "no other library process runs on this box"
      else
        say "other library processes on this box: #{holders.size}"
        holders.each { |h| say "  #{Nabu::Ops::LibraryProcesses.line(h, card: by_pid[h.pid])}" }
      end
      exit(OTHERS_FOUND) if holders.any?
    end

    desc "start KIND SCOPE | start ID", "Start a detached long run (crawl, load, embed, lemma, reuse, maintain, " \
                                        "sync, index) or a queued card"
    long_desc <<~HELP, wrap: false
      Detaches ONE long run from this terminal — it survives the session
      that started it — and records its run card (local/runs/):

        crawl SLUG       the trickle: a standing paced crawl of SLUG at its
                         declared pace (the same runner, checks, files and
                         messages as `rake "trickle:start[SLUG]"`). A crawl
                         that ends while the disk holds more of SLUG than
                         the library has loaded — whatever this run added,
                         however it ended — loads that backlog itself when
                         it was approved (started by the owner, or under a
                         written approval) and nothing else writes;
                         otherwise it leaves a QUEUED load card for SLUG,
                         the reason on the card. A long crawl whose source
                         declares a periodic load also loads between
                         slices when that load is due, fetching paused
                         (never one whose index step would rebuild the
                         whole index, nor one priced past the hours its
                         approval still leaves).
        load SLUG        load what SLUG has fetched: `nabu sync SLUG
                         --parse-only`, then `nabu index refresh SLUG` when
                         the source's index policy is deferred.
        embed corpus     `nabu embed` (the embed-flagged sources); priced
                         over a cheap count of the unembedded passages.
        lemma LANGUAGE   `nabu lemma-enrich LANGUAGE`.
        reuse SCOPE      `nabu reuse build SCOPE`.
        maintain corpus  `nabu index maintain`.
        index SLUG       `nabu index refresh SLUG --accept-long`: one
                         source's index slice, priced from its last
                         refresh stages in the ledger.
        sync SLUG        `nabu sync SLUG --accept-long`: the fetching first
                         read of a source that is no paced crawl, priced
                         from the request count and pace its adapter
                         declares (unpriced, said plainly, otherwise).
        ID               start a queued card (a crawl's load follow-up).

      Each run is priced at start from the stage-timings ledger
      (unpriced, said plainly, when it holds no timing) and asks the
      overlap table with its own kind; its log sits beside its card.

      The owner — a command typed at a terminal — starts any of them. The
      loop (no terminal, or NABU_RUN_BY=loop) starts one under an answered
      run request for exactly that kind and scope; holding none, the TOOL
      decides by the ask rule (`nabu runs price` shows it): the job is
      priced now from the library's own timing records (a load: a
      time-boxed parse sample and the ledger's rates); priced under the
      #{Nabu::Ops::RunPricing::ASK_LINE / 60}-minute line it starts as the loop's own run, stopped cleanly at
      #{Nabu::Ops::RunPricing::LIMIT_FACTOR}x its price (#{Nabu::Ops::RunPricing::LIMIT_FLOOR / 60} minutes at least); priced over it, the start files
      a run request instead — given --what (what the job is) and
      --follows (what follows it by itself; "nothing" is an answer) —
      with the estimate, its basis, the limit and why it is asked, and
      nothing starts; the owner answers `bin/nabu yes NAME` or
      `bin/nabu no NAME`. --hours may lower the limit, never raise it
      past #{Nabu::Ops::RunPricing::LIMIT_FACTOR}x the price.

      A PRICED paced crawl the loop starts never asks, whatever its
      price: it runs at once, held to #{Nabu::Ops::RunPricing::LIMIT_FACTOR}x its price (the runner stops
      cleanly between requests; the next start resumes where it
      stopped), its run card recording it as the loop's, under no
      request, with its price. It does not draw on the phase allowance
      for longer jobs (it only fetches; the overlap table still refuses a
      second fetcher on one source). An unpriced crawl asks like any
      unpriced job — the tool writes --what (the source's name and the
      price's basis) and --follows ("load SLUG") when they are not given;
      --hours is still the caller's.

      Examples:
        nabu runs start crawl wellcome
        nabu runs start load wellcome
        nabu runs start embed corpus
        nabu runs start 20261120T120000Z-load-wellcome-queued
        nabu runs start load skvr --what "First load of SKVR: 89,247 songs" \
          --follows "a search probe, then the source is wired" --queue-row ROW
    HELP
    option :what, type: :string, banner: "TEXT", desc: "The loop's request: what the job is (required to ask)"
    option :follows, type: :string, banner: "TEXT",
                     desc: "The loop's request: what follows it by itself (required to ask; \"nothing\" allowed)"
    option :queue_row, type: :string, banner: "ROW", desc: "The loop's request: the queue row it serves"
    option :decision, type: :string, banner: "ITEM", desc: "The loop's request: the decision item it relates to"
    option :basket, type: :string, banner: "LABEL", desc: "The loop's request: a basket of alike jobs (LABEL-DAY)"
    option :hours, type: :numeric, banner: "N",
                   desc: "The limit in hours: may lower the rule's (3x the price), never raise it"
    option :passages, type: :numeric, banner: "N",
                      desc: "load: its passages when the parse cannot be measured; embed, lemma: a passages limit"
    option :bytes, type: :numeric, banner: "N", desc: "The loop's request: store growth asked (embed, lemma, reuse)"
    option :share, type: :numeric, banner: "PCT", desc: "The loop's request: a percent of the whole named by --of"
    option :of, type: :string, banner: "WHOLE", desc: "The whole a --share is of (embed: unembedded)"
    def start(*args)
      control = long_run_control
      request = run_request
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

    desc "price KIND SCOPE", "The price of a long run now, its limit, and whether a loop start would ask"
    long_desc <<~HELP, wrap: false
      Prices a job exactly as a loop start would (the ask rule,
      architecture §20), reading only: the stage-timings ledger's rate
      table, the source's last sync and — for a load — a discover of its
      fetched tree and a parse sample time-boxed at #{Nabu::Ops::RunPricing::SAMPLE_SECONDS} s. Prints the
      estimate and its basis, what the job changes, the limit it would be
      stopped at, and whether the loop's start would run without asking
      or file a request. Writes nothing.

      --rates prints the rate table too; --passages N prices a load whose
      parse cannot be measured.

      Examples:
        nabu runs price load skvr
        nabu runs price load ud --json
        nabu runs price crawl wellcome --rates
    HELP
    option :rates, type: :boolean, default: false, desc: "Print the rate table the price reads"
    option :passages, type: :numeric, banner: "N", desc: "A load's passages when the parse cannot be measured"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def price(kind, scope)
      quote = long_run_control.quote(kind: kind, scope: scope,
                                     request: Nabu::Ops::LongRuns::Request.new(passages: options[:passages]))
      return say(JSON.pretty_generate(price_json(kind, scope, quote))) if options[:json]

      price_lines(kind, scope, quote).each { |line| say line }
    rescue Nabu::Ops::LongRuns::Refused => e
      raise Thor::Error, "runs price: #{e.message}"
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

      The roster closes with the paced long runs the runner cannot run:
      the sources that pace their own fetch outside the paced-crawl
      declaration (each with why), read by `bin/nabu sync SLUG` — then
      the index refreshes owed: every source whose index slice reads
      pending (a refresh that did not finish) or, for a source whose
      index is deferred, behind its loaded text, each with the run that
      refreshes it, `bin/nabu runs start index SLUG`.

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
      registry = Nabu::SourceRegistry.load(config.sources_path)
      refreshes = Nabu::Ops::RunRoster.refresh_reader(fulltext_path: config.fulltext_path,
                                                      catalog_path: config.catalog_path, registry: registry)
      roster = Nabu::Ops::RunRoster.new(registry: registry,
                                        canonical_dir: config.canonical_dir, local_dir: config.local_dir, alive: alive,
                                        ledger: Nabu::Ops::LoadBacklog.ledger(config.history_path),
                                        index_state: index, documents: documents, refreshes: refreshes)
      return roster_all(roster) if slug.nil?

      if (note = roster.off_rail_note(slug))
        raise Thor::Error, "runs roster: #{note}"
      end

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

    # The older words, kept one release as aliases of the run requests'
    # commands (`nabu requests`, `nabu yes NAME` / `nabu no NAME`); each
    # prints its new form on every use.
    desc "approve KIND SCOPE", "Removed: the owner starts a run with `bin/nabu runs start KIND SCOPE`"
    def approve(*_args)
      raise Thor::Error, "runs approve: removed: start it yourself with bin/nabu runs start KIND SCOPE"
    end

    desc "approvals", "Renamed: `bin/nabu requests` (one card: `bin/nabu requests show NAME`)"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def approvals
      say "(runs approvals is now: bin/nabu requests)" unless options[:json]
      Nabu::RequestsCLI.new([], json: options[:json]).list
    end

    desc "requests", "Renamed: `bin/nabu requests`"
    option :json, type: :boolean, default: false, desc: "Machine-readable output"
    def requests
      say "(runs requests is now: bin/nabu requests)" unless options[:json]
      Nabu::RequestsCLI.new([], json: options[:json]).list
    end

    desc "release NAME", "Renamed: `bin/nabu requests withdraw NAME --reason \"...\"`"
    option :reason, type: :string, default: "handed back (runs release)", banner: "TEXT", desc: "Why, in words"
    def release(ref)
      say "(runs release is now: bin/nabu requests withdraw NAME --reason \"...\")"
      Nabu::RequestsCLI.new([ref], reason: options[:reason]).withdraw(ref)
    end

    desc "revoke NAME", "Renamed: `bin/nabu no NAME`"
    def revoke(ref)
      say "(runs revoke is now: bin/nabu no NAME)"
      Nabu::CLI.new.no(ref)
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

        block = Nabu::Ops::RunRoster.off_rail_block(roster.off_rail) +
                Nabu::Ops::RunRoster.refresh_block(roster.refreshes)
        return say(Nabu::Ops::RunRoster.render(roster.rows) + block) if options[:detail]

        say(Nabu::Ops::RunRoster.table(roster.rows, width: Nabu::Ops::RunRoster::Table.width) + block)
      end

      def find_card(ref, verb)
        run_cards.find(ref) or raise Thor::Error, "runs #{verb}: no run card matches #{ref.inspect}"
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

      # The loop's flags as a LongRuns::Request.
      def run_request
        Nabu::Ops::LongRuns::Request.new(what: options[:what], follows: options[:follows],
                                         queue_row: options[:queue_row], decision: options[:decision],
                                         basket: options[:basket], passages: options[:passages],
                                         limits: limits_option)
      end

      def price_lines(kind, scope, quote)
        price = quote[:price]
        decision = quote[:decision]
        lines = ["#{kind} #{scope}: #{price.priced? ? "~#{span(price.seconds)}" : 'no price'} — #{price.note}"]
        lines << "changes: #{changes_words(price.changes)}" if price.changes && !price.changes.empty?
        lines << (quote[:limit] ? "limit: #{span(quote[:limit])} — #{quote[:limit_reason]}" : "limit: given by --hours")
        lines << if decision.ask
                   "a loop start: ASKS — #{decision.why} (it files a run request; #{ask_needs(kind, price)})"
                 else
                   "a loop start: runs without asking — #{decision.why}"
                 end
        lines.concat(quote[:rates].lines) if options[:rates]
        lines
      end

      # What a loop start's request needs typed: a paced crawl's what and
      # follows the tool writes itself; a job with no price needs --hours.
      def ask_needs(kind, price)
        hours = price.priced? ? nil : "--hours N"
        unless kind == "crawl"
          return hours ? "--what, --follows and #{hours} required" : "--what and --follows required"
        end

        "#{hours || 'nothing more'} required — the tool writes what the job is and what follows it"
      end

      def changes_words(changes)
        parts = []
        parts << "#{Nabu::Eta.commas(changes['documents'])} documents" if changes["documents"]
        parts << "~#{Nabu::Eta.commas(changes['passages'])} passages" if changes["passages"]
        parts << "~#{Nabu::Eta.commas(changes['remaining'])} items to fetch" if changes["remaining"]
        parts << "disk ~#{format('%.1f', changes['disk_bytes'] / 1e9)} GB" if changes["disk_bytes"]
        parts << changes["note"] if changes["note"]
        parts.join(" · ")
      end

      def price_json(kind, scope, quote)
        price = quote[:price]
        decision = quote[:decision]
        { "kind" => kind, "scope" => scope, "estimate_seconds" => price.seconds, "basis" => price.note,
          "whole_index" => price.whole_index, "changes" => price.changes, "limit_seconds" => quote[:limit],
          "limit_reason" => quote[:limit_reason], "asks" => decision.ask, "why" => decision.why,
          "ask_line_seconds" => Nabu::Ops::RunPricing::ASK_LINE, "phase_budget_seconds" => decision.budget,
          "tally_seconds" => decision.tally, "rates" => quote[:rates].to_json_h }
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
         ["price", price_text(card)], ["started by", card.started_by || "—"],
         ["approval", card.approval || "—"], *(card.note ? [["note", card.note]] : []), ["log", card.log || "—"],
         ["result", card.result || "—"], ["card", card.path]]
      end

      def heartbeat_note(card)
        return " (no heartbeat declared — never reads stalled)" if card.heartbeat_every.nil?

        " (declared every #{span(card.heartbeat_every)}; stalled after " \
          "#{span(card.heartbeat_every * Nabu::Ops::RunCards::STALL_FACTOR)} of silence)"
      end

      def price_text(card)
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
