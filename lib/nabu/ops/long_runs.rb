# frozen_string_literal: true

require "English"
require "time"

require_relative "../errors"
require_relative "../duration_format"
require_relative "../process_probe"
require_relative "../paced_crawl_sample"
require_relative "run_cards"
require_relative "run_admission"
require_relative "run_approvals"
require_relative "run_pricing"
require_relative "load_cost"
require_relative "detached_spawn"
require_relative "owner_alarm"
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
    #             writes its own crawl card. A crawl that ends while its
    #             source's unloaded backlog stands (held on disk beyond what
    #             is loaded, whatever this run added) loads it itself when
    #             it was APPROVED (started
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
    #   index     `nabu index refresh SLUG --accept-long`: one source's
    #             index slice, priced from its last refresh stages in the
    #             ledger (LongRuns.index_price)
    #   sync      `nabu sync SLUG --accept-long`: the first, fetching read
    #             of a source that is no paced crawl (an indexed wikisource
    #             read page by page), priced from the adapter's own
    #             declared read (LongRuns.sync_price)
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
    # terminal — RunCards.started_by), always; the loop under an answered
    # run request of exactly that kind and scope (Ops::RunApprovals), or —
    # holding none — as the ASK RULE says (Ops::RunPricing): the job is
    # priced now from the library's own timing records; priced under the
    # half-hour line (or inside the phase allowance) it starts as the
    # loop's own run, stopped cleanly at its limit (3× the price, a
    # transient guard that writes nothing); priced over it, the start
    # files a run request (what the job is and what follows, from the
    # caller; the estimate, its basis, the limit and why it is asked, from
    # the rule) and does not start. The runner holds a run to its limits
    # (RunApprovals::Guard) and stops it cleanly at one; a restart counts
    # what earlier runs under the request consumed. Only the owner
    # answers. A detached child never asks who is calling: it inherits its
    # card's starter and request (the crawl child is handed both by its
    # spawn).
    module LongRuns
      class Refused < Nabu::Error; end
      # The loop's start was priced over the line and filed (or found) a
      # run request instead: the run did not start; the line names the
      # request the owner answers.
      class Requested < Refused; end

      # What the loop gives with a start (`runs start` flags): what the job
      # is and what follows it by itself (both required for a request),
      # the queue row, decision item and basket it belongs to, the
      # passages it loads (a load whose parse cannot be measured), and the
      # limits it asks (RunApprovals::Limits — hours may only lower the
      # rule's limit).
      Request = Data.define(:what, :follows, :limits, :queue_row, :decision, :basket, :passages) do
        def initialize(what: nil, follows: nil, limits: RunApprovals::Limits.new, queue_row: nil, decision: nil,
                       basket: nil, passages: nil)
          super
        end
      end

      # A loop start the ask rule lets through: its price, the limit it is
      # stopped at and the rule's verdict.
      Unasked = Data.define(:price, :limit_seconds, :decision)

      # The approval argument of a run the loop started without asking:
      # "limit:SECONDS" — the child holds it to a transient guard.
      TRANSIENT = Trickle::TRANSIENT

      # The kinds `nabu runs start` starts.
      STARTABLE = %w[crawl load embed lemma reuse maintain sync index].freeze
      # The kinds whose run is one `bin/nabu` command in a StepRun.
      COMMAND_KINDS = %w[embed lemma reuse maintain sync index].freeze
      # The refusal line's head for a starter the rule does not admit.
      OWNER_ONLY = "long runs are started by the owner"
      BIN = File.join(DetachedSpawn::ROOT, "bin", "nabu")
      LOAD_SCRIPT = "require 'nabu'; require 'nabu/ops/long_runs'; Nabu::Ops::LongRuns.load_main(*ARGV)"
      RUN_SCRIPT = "require 'nabu'; require 'nabu/ops/long_runs'; Nabu::Ops::LongRuns.run_main(*ARGV)"
      CHAIN_SCRIPT = "require 'nabu'; require 'nabu/ops/long_runs'; Nabu::Ops::LongRuns.chain_main(*ARGV)"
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

      # The run-request kinds a finished plain sync of a source did IN
      # FULL: "load" (its load ran — not --fetch-only) and "crawl" (it
      # fetched, and every paced lane's last slice reached its cone's end,
      # PacedCrawl.cone_done? — a slice short of it is not the crawl's job
      # done), and "sync" (a source that is no paced crawl, fetched and
      # loaded: the fetching read `runs start sync` runs). Read offline from
      # the crawl ledgers.
      def self.kinds_done_by_sync(adapter:, canonical:, parse_only:, fetch_only:)
        kinds = fetch_only ? [] : ["load"]
        return kinds if parse_only

        unless adapter.respond_to?(:paced_crawls)
          kinds << "sync" unless fetch_only
          return kinds
        end

        lanes = adapter.paced_crawls(canonical).values
        kinds << "crawl" if lanes.any? && lanes.all? { |lane| PacedCrawl.cone_done?(lane.last_slice) }
        kinds
      end

      # A plain sync's close of the answered requests it did the job of
      # (RunApprovals#close_by_sync!): the cards it ended. The step of a
      # detached run (its run's card id in NABU_RUN_PARENT, +env+) closes
      # nothing: its run ends its own card when every step is done, so a
      # first step never closes the request before the rest has run.
      def self.close_requests_done_by_sync(config:, entry:, parse_only:, fetch_only:, done:, env: ENV)
        return [] if parent_id(env: env)

        kinds = kinds_done_by_sync(adapter: entry.build_adapter, canonical: File.join(config.canonical_dir, entry.slug),
                                   parse_only: parse_only, fetch_only: fetch_only)
        gateway = RunApprovals.new(dir: RunApprovals.dir(config.local_dir))
        kinds.flat_map { |kind| gateway.close_by_sync!(kind: kind, scope: entry.slug, done: done) }
      end

      # The card id of the run this process is a step of (nil = none).
      def self.parent_id(env: ENV)
        value = env.fetch(PARENT_ENV, "").to_s.strip
        value.empty? ? nil : value
      end

      # +whole_index+: the price includes a whole-index shadow rebuild (the
      # load's index step passes the rewrite ceiling) — the periodic load
      # rule never starts one between slices (Trickle's periodic_load!);
      # +changes+: what the run changes (RunPricing::Price).
      Price = RunPricing::Price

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
        load_seconds = load.seconds
        if rows && (fit = LoadCost.fit(ledger, slug: slug))
          load_seconds = fit.seconds(read: rows, written: added)
          load_text = "load ~#{Nabu::Eta.format_seconds(load_seconds)} (#{Nabu::Eta.commas(rows)} documents read, " \
                      "the #{Nabu::Eta.commas(added)} the crawl added written; #{fit.describe})"
        end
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
        Price.new(seconds: load_seconds + stages.sum(&:seconds), whole_index: whole,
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
        when "index" then index_price(ledger, scope)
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

      # A fetching sync's price (the sync kind): the adapter's OWN
      # declaration of its whole read — the class method
      # `fetch_declaration` → {requests:, delay:}, the requests a full
      # fetch makes and the seconds it waits between them — priced
      # requests × delay. That is the fetch alone: the answers' own time
      # and the parse, load and index after it are not in it, and the
      # note says so. No declaration = unpriced, said plainly.
      def self.sync_price(entry)
        klass = entry.build_adapter.class
        declared = klass.respond_to?(:fetch_declaration) ? klass.fetch_declaration : nil
        requests = declared&.fetch(:requests, nil)
        delay = declared&.fetch(:delay, nil)
        changes = { "note" => "fetches into canonical/#{entry.slug}, then loads and indexes it" }
        unless requests.to_i.positive? && delay
          return Price.new(seconds: nil, changes: changes,
                           note: "unpriced — #{entry.slug}'s adapter declares no request count and pace for its read")
        end

        Price.new(seconds: requests * delay.to_f, changes: changes.merge("remaining" => requests),
                  note: "sync: #{Nabu::Eta.commas(requests)} requests × #{format('%g', delay)} s declared pace (the " \
                        "adapter's own declaration) — the fetch alone; the answers' own time and the load after it " \
                        "are not in it")
      end

      # An index run's price: the source's last index refresh stages
      # (IndexWatcher::REFRESH_STAGES under the sync kind — a sync's index
      # step and `index refresh` record the same stages), latest per stage.
      def self.index_price(ledger, scope)
        rows = ledger ? Nabu::Store::StageTimings.latest_per_stage(ledger, kind: "sync") : []
        rows = rows.select { |row| row[:scope] == scope && Nabu::IndexWatcher::REFRESH_STAGES.include?(row[:stage]) }
        seconds = rows.sum { |row| row[:seconds].to_f }
        unless seconds.positive?
          return Price.new(seconds: nil, note: "unpriced — the ledger holds no index refresh timing for #{scope}")
        end

        stages = Nabu::IndexWatcher::REFRESH_STAGES & rows.map { |row| row[:stage] }
        Price.new(seconds: seconds, note: "ledger: #{scope}'s last index refresh stages (#{stages.join(', ')})")
      end
      private_class_method :index_price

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
        when "sync" then [["sync", [BIN, "sync", scope, "--accept-long"]]]
        when "index" then [["index refresh", [BIN, "index", "refresh", scope, "--accept-long"]]]
        else raise Refused, "#{kind} is not a command kind (#{COMMAND_KINDS.join(', ')})"
        end
      end

      # The detached load child's entry (spawned by Control through
      # DetachedSpawn): a new session, the queued card taken as this run
      # (a card that cannot be taken — cancelled, started twice — refuses
      # the run), INT/TERM turned into the stop.
      # +flag+ WAIT_FLAG: the run waits its turn first (LongRuns.await_turn).
      def self.load_main(slug, card_id, approval_id = nil, flag = nil)
        child_main("load", slug, card_id, approval_id, wait: flag == WAIT_FLAG) do |config, card, guard, alarm|
          build_run(config, ChainItem.new(kind: "load", scope: slug, card_id: card_id, approval_id: approval_id),
                    card: card, guard: guard, alarm: alarm)
        end
      end

      # The detached child of a command kind (embed, lemma, reuse,
      # maintain): as load_main, its one step the kind's command.
      def self.run_main(kind, scope, card_id, approval_id = nil, flag = nil)
        child_main(kind, scope, card_id, approval_id, wait: flag == WAIT_FLAG) do |config, card, guard, alarm|
          build_run(config, ChainItem.new(kind: kind, scope: scope, card_id: card_id, approval_id: approval_id),
                    card: card, guard: guard, alarm: alarm)
        end
      end

      # The run body of one item (a load or a command kind), not yet run.
      # +alarm+: rung once at its end (nil = none — a basket rings once,
      # at the chain's end).
      def self.build_run(config, item, card:, guard:, alarm: nil, out: $stdout)
        if item.kind == "load"
          registry = Nabu::SourceRegistry.load(config.sources_path)
          entry = registry[item.scope] or raise Refused, "unknown source: #{item.scope}"
          finished = load_finished(-> { unloaded_backlog(config, registry, item.scope) })
          LoadRun.new(slug: item.scope, deferred: entry.index_deferred?, card: card, guard: guard, whole_index: true,
                      finished: finished, alarm: alarm, out: out)
        else
          StepRun.new(kind: item.kind, scope: item.scope, card: card, guard: guard, alarm: alarm, out: out,
                      steps: command_steps(item.kind, item.scope, passages: guard&.passages),
                      finished: command_finished(item.kind))
        end
      end

      # A BASKET answered whole runs in series in ONE detached child
      # (architecture §20, "Who starts"): ARGV is the items, four words
      # each (kind, scope, run card id, request id), in order.
      def self.chain_main(*words)
        Process.setsid
        $stdout.sync = true
        $stderr.sync = true
        config = Nabu::Config.load
        items = words.each_slice(4).map do |kind, scope, card_id, approval_id|
          ChainItem.new(kind: kind, scope: scope, card_id: card_id, approval_id: approval_id)
        end
        chain = Chain.new(items: items, cards: cards(config.local_dir), approvals: approvals(config.local_dir),
                          alarm: OwnerAlarm.for(config.local_dir), out: $stdout,
                          begin_item: ->(item) { begin_child(config, item, wait: true) },
                          run_item: lambda { |item, card, guard, running|
                            ENV[PARENT_ENV] = item.card_id
                            File.open(cards(config.local_dir).log_path(item.card_id), "a") do |io|
                              io.sync = true
                              run = build_run(config, item, card: card, guard: guard, out: io)
                              running.current = run
                              run.run!
                            end
                          })
        %w[TERM INT].each { |signal| trap(signal) { chain.request_stop! } }
        chain.run!
        exit 0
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

      # The child's own begin and its run. Under a request the run rings
      # the owner's alarm at its end (OwnerAlarm, the box's settings).
      def self.child_main(kind, scope, card_id, approval_id, wait: false)
        Process.setsid
        $stdout.sync = true
        $stderr.sync = true
        approval_id = nil if approval_id.to_s.empty?
        # A run the loop started without asking carries its limit, not a
        # request ("limit:SECONDS"): a transient guard, no request, no alarm.
        transient = approval_id if approval_id.to_s.start_with?(TRANSIENT)
        approval_id = nil if transient
        config = Nabu::Config.load
        item = ChainItem.new(kind: kind, scope: scope, card_id: card_id, approval_id: approval_id)
        card, guard = begin_child(config, item, wait: wait, transient: transient)
        exit 0 if card.nil? # cancelled while it waited its turn: nothing ran
        ENV[PARENT_ENV] = card_id
        run = yield(config, card, guard, approval_id && OwnerAlarm.for(config.local_dir))
        %w[TERM INT].each { |signal| trap(signal) { run.request_stop! } }
        exit(run.run!)
      rescue Refused, RunApprovals::Refused, RunApprovals::Error => e
        warn("#{Time.now.utc.iso8601} REFUSED #{kind} #{scope}: #{e.message}")
        exit 1
      end
      private_class_method :child_main

      # One item of a run: its kind, scope, run card and request (nil =
      # none).
      ChainItem = Data.define(:kind, :scope, :card_id, :approval_id)

      # The argument a child is spawned with when it must wait its turn.
      WAIT_FLAG = "--wait"
      # const: seconds between a waiting child's asks of the overlap table
      WAIT_POLL = 30
      # const: seconds the answer watches for its child's run to begin under the request
      BEGIN_WAIT = 10

      # The child's first acts, testable in-process (the suite's spawner
      # stands in for the child with them): with +wait+, its turn awaited
      # OUTSIDE the request's clock (await_turn — nil when it was cancelled
      # meanwhile); the queued run card taken as this run; then, under a
      # request, the Guard begun (the request reads running, the run's log
      # on its entry). A begin the request refuses closes the run card
      # with the refusal and raises. Returns [card recorder, guard or nil].
      def self.begin_child(config, item, wait: false, pid: Process.pid, sleeper: ->(seconds) { sleep(seconds) },
                           out: $stdout, gateway: nil, run_cards: nil, transient: nil)
        run_cards ||= cards(config.local_dir)
        gateway ||= approvals(config.local_dir)
        card = RunCards::Recorder.new(cards: run_cards, warn: ->(line) { warn("#{Time.now.utc.iso8601} #{line}") })
        take = -> { card.adopt!(item.card_id, pid: pid) }
        if wait
          taken = await_turn(item, cards: run_cards, approvals: gateway, sleeper: sleeper, out: out, take: take)
          return [nil, nil] if taken.nil?
        else
          taken = take.call
        end
        raise Refused, "run card #{item.card_id} could not be taken (no longer queued?)" unless taken

        begin
          guard = transient && guard_for(config, item.kind, item.scope, item.card_id, transient)
          guard ||= item.approval_id && RunApprovals::Guard.begin!(
            approvals: gateway, approval_id: item.approval_id, run_id: item.card_id, pid: pid,
            size: size_meter(config, kind: item.kind, scope: item.scope), log: run_cards.log_path(item.card_id)
          )
        rescue RunApprovals::Refused, RunApprovals::Error => e
          card.finish!(state: "finished", exit_status: 1, result: "#{item.kind} #{item.scope} refused: #{e.message}")
          raise
        end
        [card, guard]
      end

      # A child answered while another run held the way waits here, its
      # queued card noting behind what, asking the overlap table every
      # WAIT_POLL seconds — before its Guard begins, so the wait spends
      # none of its limit. Once nothing is in the way, the turn is taken
      # (+take+: the card adopted — its value returned) under the run
      # cards' turn lock, the live runs looked at again inside it: two runs
      # waiting behind one writer never both begin when it ends — the
      # second sees the first and waits behind it, in series. nil when the
      # run was cancelled meanwhile: its request ended (the owner's no) —
      # the queued card is then cancelled here — or the queued card itself
      # was cancelled (`runs stop ID`).
      def self.await_turn(item, cards:, approvals:, sleeper:, out:, take: -> { true })
        noted = nil
        loop do
          request = item.approval_id && approvals.find(item.approval_id)
          card = cards.find(item.card_id)
          return nil unless card&.queued?

          if request&.ended?
            cards.cancel!(item.card_id, result: "cancelled before it started: request #{request.name} ended " \
                                                "(#{request.outcome}) while it waited")
            out.puts("#{Time.now.utc.iso8601} CANCELLED #{item.kind} #{item.scope}: request #{request.name} ended " \
                     "(#{request.outcome}) while it waited")
            return nil
          end

          blocker = blocker_of(item, cards)
          if blocker.nil?
            taken = cards.turn do
              blocker = blocker_of(item, cards)
              blocker.nil? ? [take.call] : nil
            end
            return taken.first if taken
          end

          note = "waits behind #{describe(blocker)}"
          unless note == noted
            cards.note!(item.card_id, note: note)
            out.puts("#{Time.now.utc.iso8601} WAIT #{item.kind} #{item.scope}: #{note} — the limit is not spent " \
                     "while it waits")
            noted = note
          end
          sleeper.call(WAIT_POLL)
        end
      end

      # The first live run (a RunCards::Card) a start of +kind+ over
      # +scope+ would have to wait behind: one the overlap table refuses
      # beside (a rebuild, one run per side store) or queues behind (a
      # catalog writer, which would otherwise hold the run on the write
      # lock with its clock running); nil when none is in the way.
      def self.blocker(kind:, scope:, live:)
        live.find do |card|
          verdict = RunAdmission.decide(kind: kind, scope: scope, live: [card])
          !verdict.admit? || verdict.notes.any? { |note| note.start_with?("queues behind") }
        end
      end

      # The live run +item+ would wait behind now (its own card aside).
      def self.blocker_of(item, cards)
        blocker(kind: item.kind, scope: item.scope, live: cards.live.reject { |other| other.id == item.card_id })
      end

      # "load lnb-newspapers (pid 20057)".
      def self.describe(card) = "#{card.kind} #{card.scope}#{" (pid #{card.pid})" if card.pid}"

      # The basket's chain (chain_main), testable in-process: each item in
      # turn — skipped when its request ended before its turn (the owner's
      # no), else begun (+begin_item+: item → [card, guard], waiting its
      # turn) and run (+run_item+: item, card, guard, chain → exit status)
      # with its own card, Guard and outcome; a failed item does not stop
      # the chain, a stop request does (the item in flight stops, the rest
      # are cancelled). The owner's alarm rings ONCE, at the chain's end,
      # after one line per item.
      class Chain
        def initialize(items:, cards:, approvals:, alarm:, out:, begin_item:, run_item:)
          @items = items
          @cards = cards
          @approvals = approvals
          @alarm = alarm
          @out = out
          @begin_item = begin_item
          @run_item = run_item
          @stop = false
          @current = nil
        end

        # The run in flight (a StepRun), told of a stop request.
        attr_writer :current

        def request_stop!
          @stop = true
          @current&.request_stop!
        end

        # The one line per item, in order.
        def run!
          lines = @items.map { |item| one(item) }
          line("CHAIN END: #{lines.size} item(s)")
          lines.each { |text| line("  #{text}") }
          line("ALARM #{@alarm ? @alarm.ring! : 'no alarm'}")
          lines
        end

        private

        def one(item)
          request = item.approval_id && @approvals.find(item.approval_id)
          name = request&.name || "#{item.kind} #{item.scope}"
          return cancel(item, name, "the chain was stopped before its turn") if @stop
          return cancel(item, name, "request #{name} ended (#{request.outcome}) before its turn") if request&.ended?

          card, guard = @begin_item.call(item)
          return "#{name}: not started — cancelled while it waited its turn" if card.nil?

          line("ITEM #{name}: #{item.kind} #{item.scope} (run card #{item.card_id})")
          status = @run_item.call(item, card, guard, self)
          @current = nil
          after = item.approval_id && @approvals.find(item.approval_id)
          "#{name}: #{after&.outcome || 'ended'} (exit #{status}) — #{@cards.find(item.card_id)&.result}"
        rescue Nabu::Error => e
          "#{name}: not run — #{e.message}"
        end

        def cancel(item, name, why)
          @cards.cancel!(item.card_id, result: "cancelled before it started: #{why}") if
            @cards.find(item.card_id)&.queued?
          "#{name}: skipped — #{why}"
        end

        def line(text) = @out.puts("#{Time.now.utc.iso8601} #{text}")
      end

      # The child's guard: under a request (its id), the request's Guard;
      # for a run the loop started without asking ("limit:SECONDS"), a
      # transient guard over that limit that writes nothing; else none.
      def self.guard_for(config, kind, scope, card_id, approval_id)
        return nil if approval_id.nil? || approval_id.to_s.empty?

        if approval_id.to_s.start_with?(TRANSIENT)
          seconds = Float(approval_id.to_s.delete_prefix(TRANSIENT))
          return RunApprovals::Guard.transient(allotted: RunApprovals::Budget.new(seconds: seconds, passages: nil,
                                                                                  bytes: nil))
        end

        RunApprovals::Guard.begin!(approvals: approvals(config.local_dir), approval_id: approval_id, run_id: card_id,
                                   pid: Process.pid, size: size_meter(config, kind: kind, scope: scope))
      end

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
        # +alarm+: the owner's alarm (OwnerAlarm — #ring! → one line), rung
        # once after the run's end is written (nil = none).
        def initialize(kind:, scope:, steps:, card:, out: $stdout, streamer: Nabu::Shell.method(:stream),
                       clock: MONOTONIC, now: -> { Time.now.utc }, guard: nil, interrupt: GROUP_INT,
                       monitor: MONITOR, finished: nil, alarm: nil)
          @kind = kind
          @alarm = alarm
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
          @guard&.finish!(ending: state, passages: @processed, finished: job_finished(state, exit_status),
                          exit_status: exit_status, result: result)
          @card.finish!(state: state, exit_status: exit_status, result: result)
          line("ALARM #{@alarm.ring!}") if @alarm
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
        # on what it writes). +pricer+: the ask rule's pricer (price(kind:,
        # scope:, passages:) → Price, and rates → RunPricing::RateTable;
        # default RunPricing::Pricer over this box). +budget+: the phase
        # allowance for over-the-line jobs (RunPricing::PHASE_BUDGET).
        def initialize(config:, registry:, cards:, out: $stdout, started_by: RunCards.started_by,
                       terminal: RunCards.at_terminal?,
                       spawner: DetachedSpawn.method(:spawn), alive: ProcessProbe.method(:alive?),
                       sleeper: ->(seconds) { sleep(seconds) }, signal: ->(sig, pid) { Process.kill(sig, -pid) },
                       ledger: nil, trickle: nil, approvals: nil, measure: nil, size: nil, backlog: nil,
                       index_forecast: nil, pricer: nil, budget: RunPricing::PHASE_BUDGET)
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
          @pricer = pricer || RunPricing::Pricer.new(
            config: config, registry: registry, ledger: @ledger, backlog: @backlog, index_forecast: @index_forecast,
            census: ->(kind, scope) { @measure.call(kind, scope)&.unembedded }
          )
          @budget = budget
        end

        attr_reader :approvals

        # `nabu runs start KIND SCOPE`: the scope checked, the starter rule
        # (the loop: an answered request, else the ask rule — a start
        # priced under the line runs as the loop's own, one over it files
        # +request+ as a run request), then the kind's start.
        def start!(kind:, scope:, request: nil)
          raise Refused, "#{kind} is not a kind this runner starts (#{STARTABLE.join(', ')})" unless
            STARTABLE.include?(kind)

          scope = resolve_scope(kind, scope)
          rehearse_crawl!(@registry[scope]) if kind == "crawl" && @started_by != "owner"
          grant = authorize!(kind, scope, request)
          approval = grant.is_a?(Unasked) ? nil : grant
          unasked = grant if grant.is_a?(Unasked)
          case kind
          when "crawl" then start_crawl(@registry[scope], approval: approval, unasked: unasked)
          when "load" then start_load(@registry[scope], approval: approval, unasked: unasked)
          else start_command(kind, scope, approval: approval, unasked: unasked)
          end
        end

        # `rake trickle:sample[slug]`: THE WIDER SAMPLE alone (the one call
        # a lane runs before its long read is handed on) — its one-line
        # report. Its list must be held (a sync or a crawl start fetches it):
        # a sample that read nothing because the list is not held is
        # refused, so the call ends non-zero rather than reading as clean.
        def sample!(scope)
          slug = resolve_scope("crawl", scope)
          @last_sample = nil
          line = sample_crawl(slug)
          raise Refused, "#{slug}: #{line}" if @last_sample&.read_nothing?

          line
        end

        # `nabu yes NAME`: the owner's answered request +record+ (a
        # RunApprovals::Card, answered — or running with no live run, the
        # restart after a death) starts at once through the kind's own
        # start, the card its approval: the Guard holds the run to the
        # card's limit and the run is charged to it. The owner shortcut of
        # #authorize! is NOT taken (it would leave the run unguarded and
        # uncharged). Beside a live writer the run is admitted to wait its
        # turn (the child's await_turn) instead of refused. Returns the
        # child's pid.
        def start_answered!(record)
          raise Refused, "#{record.name} is #{record.state} — only an answered request starts" unless
            record.in_force?

          scope = resolve_scope(record.kind, record.scope)
          case record.kind
          when "crawl" then start_crawl(@registry[scope], approval: record).tap { answered_tail(record) }
          when "load" then start_load(@registry[scope], approval: record, answered: true)
          else start_command(record.kind, scope, approval: record, answered: true)
          end
        end

        # `nabu yes BASKET`: the basket's answered items run in SERIES in
        # one detached child (LongRuns.chain_main) — each with its own run
        # card, Guard, turn and outcome; the alarm rings once at the
        # chain's end. A crawl item runs beside the chain as its own crawl
        # (a crawl writes no catalog). Returns the chain child's pid (nil
        # when the basket held only crawls).
        def start_basket!(basket, records)
          crawls, chained = records.partition { |record| record.kind == "crawl" }
          crawls.each { |record| start_answered!(record) }
          return nil if chained.empty?

          words = chained.flat_map do |record|
            scope = resolve_scope(record.kind, record.scope)
            raise Refused, "unknown source: #{scope}" if record.kind == "load" && @registry[scope].nil?

            id = @cards.queue!(kind: record.kind, scope: scope, queued_by: "nabu yes #{basket}")
            @cards.prime!(id, started_by: @started_by, log: @cards.log_path(id), price_seconds: record.estimate_seconds,
                              price_note: record.basis, approval: record.id)
            @cards.note!(id, note: "waits its turn in basket #{basket}")
            [record.kind, scope, id, record.id]
          end
          log = File.join(@cards.dir, "basket-#{basket}-#{Time.now.utc.strftime('%Y%m%dT%H%M%SZ')}.log")
          pid = @spawner.call(script: CHAIN_SCRIPT, args: words, log: log)
          settle!(pid, log, "basket #{basket}")
          total = chained.sum { |record| record.estimate_seconds.to_f }
          @out.puts("basket #{basket}: started (pid #{pid}) — #{chained.size} item(s) in series: " \
                    "#{chained.map(&:name).join(', ')}; estimate ~#{Nabu::Eta.format_seconds(total)} in all, " \
                    "each held to its own limit")
          @out.puts("log: #{log}")
          @out.puts("the alarm rings once when the last ends; each outcome is written on the register " \
                    "(stop one: bin/nabu no NAME)")
          pid
        end

        # `nabu runs start ID`: a queued card starts as its own run.
        def start_card!(card, request: nil)
          raise Refused, "run card #{card.id} is #{card.state}, not queued — only a queued card starts by id" unless
            card.queued?
          raise Refused, "a queued #{card.kind} card is not one this runner starts" unless card.kind == "load"

          entry = @registry[card.scope] or raise Refused, "unknown source: #{card.scope}"
          grant = authorize!(card.kind, card.scope, request)
          start_load(entry, card_id: card.id, approval: grant.is_a?(Unasked) ? nil : grant,
                            unasked: (grant if grant.is_a?(Unasked)))
        end

        # `nabu runs price KIND SCOPE`: the price a loop start would carry
        # now, its limit, and whether the start would ask — read-only (the
        # measurement parses a time-boxed sample; nothing is written).
        # Returns {price:, decision:, limit:, limit_reason:, rates:}.
        def quote(kind:, scope:, request: nil)
          raise Refused, "#{kind} is not a kind this runner starts (#{STARTABLE.join(', ')})" unless
            STARTABLE.include?(kind)

          scope = resolve_scope(kind, scope)
          request ||= Request.new
          price = price_now(kind, scope, request)
          decision = decide_now(kind, price)
          limit, reason = price.priced? ? limit_now(kind, scope, price, Request.new) : [nil, "no price to take 3x of"]
          { price: price, decision: decision, limit: limit, limit_reason: reason, rates: @pricer.rates }
        end

        # The crawl kind (and `rake trickle:start`): the trickle's own start.
        # A crawl its adapter declares suspended (PacedCrawl.suspension —
        # the declaration the roster reads) is refused before anything is
        # built or spawned; there is no override. +started_by+: the starter
        # the crawl's card records (default: who is calling) — a crawl a
        # transfer paused and restarts keeps its own card's starter.
        # +unasked+: the loop's start the ask rule let through — the child
        # is handed its limit ("limit:SECONDS", a transient guard its
        # runner stops cleanly at) and its price, for its card.
        def start_crawl(entry, approval: nil, started_by: nil, unasked: nil)
          adapter, canonical = crawl_adapter!(entry)
          fit!(approval, price: crawl_price(entry.slug), kind: "crawl", scope: entry.slug) if approval
          engines = adapter.respond_to?(:paced_crawls) ? adapter.paced_crawls(canonical) : {}
          refuse_listless!(entry.slug, adapter, engines)
          trickle = @trickle.call(entry.slug)
          handed = unasked ? unasked_crawl_args(unasked) : { approval: approval&.id }
          pid = trickle.start!(engines: engines, started_by: started_by || @started_by, **handed)
          unasked_crawl_report(unasked) if unasked
          pid
        rescue Trickle::Refused => e
          raise Refused, e.message
        end

        def unasked_crawl_args(unasked)
          { approval: "#{TRANSIENT}#{unasked.limit_seconds.round}", price_seconds: unasked.price.seconds,
            price_note: unasked.price.note }
        end

        def unasked_crawl_report(unasked)
          @out.puts("price: #{unasked.price.render}")
          @out.puts("not asked — #{unasked.decision.why}; stopped cleanly at its limit, " \
                    "#{Nabu::Eta.format_seconds(unasked.limit_seconds)}")
        end

        # The loop's crawl start is rehearsed up to its first request
        # BEFORE it is priced, so no request is ever filed for a crawl that
        # could not start and a read is priced from its own list: the
        # declared refusals (suspended, parked, no list and no way to
        # fetch one) are raised here, and a source holding no list whose
        # adapter can fetch one (PacedCrawl.seeds_census?) fetches it now
        # — the same list fetch the runner makes before its first slice,
        # under the source's FetchLock. A held list is left as it is.
        def rehearse_crawl!(entry)
          adapter, canonical = crawl_adapter!(entry)
          engines = adapter.respond_to?(:paced_crawls) ? adapter.paced_crawls(canonical) : {}
          return if engines.empty? || !engines.values.all?(&:universe_empty?)

          refuse_listless!(entry.slug, adapter, engines)
          note = FetchLock.hold(canonical_dir: @config.canonical_dir, slug: entry.slug) do
            adapter.ensure_crawl_census!(canonical, progress: nil)
          end
          @out.puts("#{entry.slug}: crawl list fetched — #{note || 'already held'}")
        rescue FetchLock::AlreadyHeld, Nabu::FetchError => e
          raise Refused, "#{entry.slug}: the crawl cannot start — its list could not be fetched: #{e.message}"
        end

        # The crawl's adapter and tree, its declared suspension or parking
        # refused before anything is built.
        def crawl_adapter!(entry)
          adapter = entry.build_adapter
          reason = PacedCrawl.suspension(adapter.class)
          raise Refused, "#{entry.slug} is #{PacedCrawl.suspension_note(reason)}" if reason

          parked = PacedCrawl.parking(adapter.class)
          raise Refused, "#{entry.slug} is #{PacedCrawl.parked_note(parked)}" if parked

          [adapter, File.join(@config.canonical_dir, entry.slug)]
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
          when "crawl" then paced!(@registry[scope] ? scope : raise(Refused, "unknown source: #{scope}"))
          when "load", "sync", "index" then @registry[scope] ? scope : raise(Refused, "unknown source: #{scope}")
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

        # A crawl's source must declare paced lanes: one that does not is
        # read by its sync, and every crawl call says so in one sentence —
        # before a price, a sample or a request is attempted on lanes it
        # does not have.
        def paced!(slug)
          return slug if @registry[slug].build_adapter.respond_to?(:paced_crawls)

          raise Refused, "#{slug} is not a paced crawl (its adapter declares no paced lanes): its read is its sync " \
                         "— start it with bin/nabu runs start sync #{slug}"
        end

        # nil for the owner. For the loop: the answered (or running)
        # request of exactly this kind and scope, else the ASK RULE
        # (RunPricing): the job priced now — under the line (or inside
        # the phase allowance; or any priced paced crawl, #decide_now) an
        # Unasked grant, the run started as the
        # loop's own under a transient guard at its limit; over it, a run
        # request filed (Requested) or — without what the request needs —
        # the refusal that says what is missing. Several requests in force
        # of the same kind and scope never add up: the newest governs.
        def authorize!(kind, scope, request = nil)
          return nil if @started_by == "owner"

          approval = @approvals.matching(kind: kind, scope: scope).first
          return approval if approval

          request ||= Request.new
          price = price_now(kind, scope, request)
          decision = decide_now(kind, price)
          unless decision.ask
            limit, = limit_now(kind, scope, price, request)
            return Unasked.new(price: price, limit_seconds: limit, decision: decision)
          end

          request = crawl_request(scope, request, price) if kind == "crawl"
          missing!(kind, scope, request, price, decision)
          limit, reason = limit_now(kind, scope, price, request)
          sample = sample_crawl(scope) if kind == "crawl" && fresh_request?(kind, scope)
          file_request!(kind, scope, request, price: price, decision: decision, limit: limit, reason: reason,
                                              sample: sample)
        end

        # No open card asks this job yet (a repeat start re-files nothing,
        # so it samples nothing).
        def fresh_request?(kind, scope)
          @approvals.all.none? { |card| !card.ended? && card.kind == kind && card.scope == scope.to_s }
        end

        # THE WIDER SAMPLE before a long read is asked (PacedCrawl::Sample),
        # its one-line report for the card; under the fetch lock, since a
        # served body is stored where the read would store it.
        def sample_crawl(slug)
          adapter, canonical = crawl_adapter!(@registry[slug])
          result = FetchLock.hold(canonical_dir: @config.canonical_dir, slug: slug) do
            PacedCrawl::Sample.new(adapter: adapter, workdir: canonical).run!
          end
          @last_sample = result
          @out.puts("#{slug}: wider sample before the read — #{result.line}")
          result.line
        rescue FetchLock::AlreadyHeld => e
          "not taken: #{e.message}"
        end

        # The job's price now (RunPricing — never a caller's guess); a load
        # whose parse cannot be measured and no --passages given is refused.
        def price_now(kind, scope, request)
          passages = request.passages || request.limits&.passages
          @pricer.price(kind: kind, scope: scope, passages: passages)
        rescue RunPricing::Unpriced => e
          raise Refused, "#{no_approval(kind, scope)} — the job cannot be priced: #{e.message}"
        end

        # [limit seconds, reason]: the rule's limit, or the caller's lower
        # --hours; a caller's higher one is refused.
        def limit_now(kind, scope, price, request)
          hours = request.limits&.hours
          RunPricing.limit(price: price, given: hours && (hours * 3600))
        rescue RunPricing::Unpriced => e
          raise Refused, "#{kind} #{scope}: #{e.message}"
        end

        # A request needs what the job is and what follows it (the
        # caller's), and — for a job with no price — the limit it asks; the
        # refusal names every one missing at once.
        def missing!(kind, scope, request, price, decision)
          missing = []
          missing << "--what \"what the job is\"" if request.what.to_s.strip.empty?
          missing << "--follows \"what follows it by itself\"" if request.follows.to_s.strip.empty?
          missing << "--hours N (no price to take #{RunPricing::LIMIT_FACTOR}x of)" if
            !price.priced? && request.limits&.hours.nil?
          return if missing.empty?

          raise Refused, "#{no_approval(kind, scope)} — #{decision.why}: to ask the owner, repeat the start with " \
                         "#{missing.join(' and ')}: it files a run request"
        end

        # The phase tally: over-the-line jobs the loop started unasked
        # since the last gate mark.
        def tally_now
          RunPricing.tally(cards: @cards.all, since: @approvals.gate_mark&.fetch("at", nil))
        end

        # The ask rule's verdict for +kind+. A PRICED paced crawl the loop
        # starts never asks, whatever its price (the owner's ruling of
        # 2027-01-01): its runner holds it to 3× its price (a transient
        # guard, a clean stop between requests, resumed by the next
        # slice), and it does not draw on the phase allowance — it only
        # fetches, and the overlap table admits it beside other work. An
        # unpriced crawl asks, as every unpriced job does.
        def decide_now(kind, price)
          return RunPricing.decide(price: price, tally: tally_now, budget: @budget) unless kind == "crawl"
          return RunPricing.decide(price: price, tally: 0, budget: 0) unless price.priced?

          RunPricing::Decision.new(ask: false, price: price, tally: 0, budget: 0, why: crawl_why(price))
        end

        def crawl_why(price)
          "a paced crawl priced #{RunPricing.span(price.seconds)} is the loop's to start inside an adopted phase, " \
            "held to #{RunPricing::LIMIT_FACTOR}× its price and resumed by its next slice; it does not draw on the " \
            "phase allowance (it only fetches; the overlap table admits it beside other work)"
        end

        # What a paced crawl's request says when the caller typed neither:
        # the tool says both itself — the job (the source's registered
        # name and the price's basis) and what follows it (its load).
        def crawl_request(scope, request, price)
          what = request.what.to_s.strip.empty? ? "#{crawl_label(scope)}: paced crawl — #{price.note}" : request.what
          follows = request.follows.to_s.strip.empty? ? "load #{scope}" : request.follows
          request.with(what: what, follows: follows)
        end

        def crawl_label(slug)
          klass = @registry[slug].build_adapter.class
          name = klass.respond_to?(:manifest) ? klass.manifest&.name.to_s.strip : ""
          name.empty? ? slug : "#{name} (#{slug})"
        end

        def crawl_price(slug)
          @pricer.price(kind: "crawl", scope: slug)
        rescue RunPricing::Unpriced, Nabu::Error
          Price.new(seconds: nil, note: "unpriced — the crawl's lanes could not be read")
        end

        # The loop's request in place of a start: filed with the price,
        # its basis, the limit and why it is asked (the open one of the
        # same kind and scope named instead); always raises — the run does
        # not start (what the request needs is checked first, missing!).
        def file_request!(kind, scope, request, price:, decision:, limit:, reason:, sample: nil)
          card, fresh = request_record!(kind, scope, request, price, decision, limit, reason, sample)
          answer = "the owner answers at a terminal: bin/nabu yes #{card.name} (or bin/nabu no #{card.name})"
          unless fresh
            raise Requested, "not started — #{kind} #{scope} is already asked as #{card.name} " \
                             "(#{card.state}, asked #{card.asked.day}, limit #{card.limits.render}); #{answer}"
          end

          raise Requested, "not started — #{kind} #{scope} is over the line; filed run request #{card.name}: " \
                           "estimate #{Price.new(seconds: card.estimate_seconds, note: card.basis).render}; limit " \
                           "#{card.limits.render} — #{card.limit_reason}; #{decision.why}; #{answer}"
        end

        def request_record!(kind, scope, request, price, decision, limit, reason, sample = nil)
          at = Time.now.utc
          fields = RunPricing.card_fields(price: price, decision: decision, limit: limit, limit_reason: reason, at: at,
                                          asked: false)
          limits = request.limits || RunApprovals::Limits.new
          limits = limits.with(passages: nil) if kind == "load"
          changes = fields["changes"].empty? ? { "note" => "not measured at filing" } : fields["changes"]
          @approvals.request!(kind: kind, scope: scope, what: request.what, follows: request.follows,
                              why_asked: fields["why_asked"], changes: changes,
                              estimate_seconds: fields["estimate_seconds"], basis: fields["basis"],
                              limit_seconds: limit, limit_reason: reason, limits: limits,
                              queue_row: request.queue_row, decision: request.decision,
                              basket: basket_name(request.basket, at), priced: fields["priced"], terminal: @terminal,
                              sample: sample)
        rescue RunApprovals::Refused => e
          raise Refused, "#{no_approval(kind, scope)} — the request could not be filed: #{e.message}"
        end

        # A basket's name: the loop's label and the day (label-YYYY-MM-DD);
        # a label that already ends in a day is kept.
        def basket_name(label, at)
          return nil if label.to_s.strip.empty?

          text = label.to_s.strip
          text.match?(/-\d{4}-\d\d-\d\d\z/) ? text : "#{text}-#{at.strftime('%Y-%m-%d')}"
        end

        def no_approval(kind, scope)
          head = "#{OWNER_ONLY}; the loop starts one over the line only under the owner's yes"
          last = @approvals.all.select { |card| card.kind == kind && card.scope == scope && card.ended? }
                               .max_by { |card| [card.ended_at.to_f, card.number.to_i] }
          if last
            return "#{head} — the last request for #{kind} #{scope}, #{last.name}, ended on " \
                   "#{last.ended_at.strftime('%Y-%m-%d')}: #{last.outcome} (#{last.outcome_note})"
          end

          "#{head} — none is answered for #{kind} #{scope} (bin/nabu requests lists them)"
        end

        # The approval admits this run as priced and measured now: not
        # revoked, its whole measured, no live sibling, no limit spent,
        # and a priced run's price inside the hours left. (An unpriced run
        # is bounded by the runner's own enforcement of every limit.)
        def fit!(approval, price:, kind:, scope:)
          size_now = @size.call(kind, scope)&.call
          live = @approvals.live_entry(approval)
          raise Refused, "request #{approval.name} already has a live run (#{live.id}, pid #{live.pid})" if live

          line = @approvals.refusal(approval, size_now: size_now)
          raise Refused, line if line

          left = @approvals.remaining(approval, size_now: size_now)
          return unless price.priced? && left.seconds && price.seconds > left.seconds

          raise Refused, "request #{approval.name}: the run is priced #{price.render}, more than the " \
                         "#{Nabu::Eta.format_seconds(left.seconds)} its hours limit leaves"
        end

        def admit!(kind, scope)
          verdict = RunAdmission.decide(kind: kind, scope: scope, live: @cards.live)
          raise Refused, "the overlap table refuses: #{verdict.reason}" unless verdict.admit?

          verdict
        end

        # +answered+: started by the owner's yes (#start_answered!) — beside
        # a live writer it waits its turn instead of being refused.
        # +unasked+: the loop's start the ask rule let through (its price).
        def start_load(entry, card_id: nil, approval: nil, answered: false, unasked: nil)
          slug = entry.slug
          verdict, blocker = admission!("load", slug, answered)
          price = unasked ? unasked.price : price_for(slug)
          fit!(approval, price: price, kind: "load", scope: slug) if approval
          # A fresh start takes the source's standing queued card when one
          # waits (the start is that follow-up), else queues one to take.
          id = card_id || @cards.queue!(kind: "load", scope: slug, queued_by: queued_by(answered, approval))
          steps = "sync --parse-only"
          steps += ", then index refresh (index policy deferred)" if entry.index_deferred?
          command = "sync #{slug} --parse-only#{", then index refresh #{slug}" if entry.index_deferred?}"
          launch(script: LOAD_SCRIPT, args: [slug, id], id: id, price: price, approval: approval,
                 headline: "load #{slug}", steps: steps, verdict: verdict, unasked: unasked,
                 answered: answered && { command: command, blocker: blocker })
        end

        # The command kinds: the overlap table with the kind's own
        # admission kind, the share's whole measured at the approval's first
        # start (embed), the price for the run as bounded, the fit, then
        # the card and the child.
        def start_command(kind, scope, approval: nil, answered: false, unasked: nil)
          verdict, blocker = admission!(kind, scope, answered)
          count = @measure.call(kind, scope)
          approval = measure_whole!(approval, count, kind, scope) if approval
          price = unasked ? unasked.price : command_price_for(kind, scope, count, approval)
          fit!(approval, price: price, kind: kind, scope: scope) if approval
          id = @cards.queue!(kind: kind, scope: scope, queued_by: queued_by(answered, approval))
          launch(script: RUN_SCRIPT, args: [kind, scope, id], id: id, price: price, approval: approval,
                 headline: "#{kind} #{scope}", steps: command_line(kind, scope), verdict: verdict, census: count,
                 unasked: unasked,
                 answered: answered && { command: command_line(kind, scope), blocker: blocker })
        end

        def queued_by(answered, approval) = answered ? "nabu yes #{approval.name}" : "nabu runs start"

        # The overlap table's verdict, and — for a start the owner's yes
        # made — the live run it must wait behind (LongRuns.blocker) in
        # place of a refusal: [verdict, blocker card or nil].
        def admission!(kind, scope, answered)
          return [admit!(kind, scope), nil] unless answered

          live = @cards.live
          [RunAdmission.decide(kind: kind, scope: scope, live: live),
           LongRuns.blocker(kind: kind, scope: scope, live: live)]
        end

        def command_line(kind, scope)
          LongRuns.command_steps(kind, scope).map { |_, argv| argv.drop(1).join(" ") }.first
        end

        def measure_whole!(approval, count, kind, scope)
          return approval unless approval.whole_unmeasured?
          if count.nil?
            raise Refused,
                  "request #{approval.name}: the share's whole (#{approval.limits.share_of}) cannot be measured"
          end

          @approvals.record_whole!(approval.id, name: approval.limits.share_of, value: count.unembedded,
                                                run: "measured at a start of #{kind} #{scope}")
          @approvals.find!(approval.id)
        end

        # The price of the run as it will be bounded: an embed under a
        # passages allotment is priced for the smaller of its owed count
        # and that allotment.
        def command_price_for(kind, scope, count, approval)
          return LongRuns.sync_price(@registry[scope]) if kind == "sync"

          owed = count&.unembedded
          if approval && owed
            left = @approvals.remaining(approval, size_now: @size.call(kind, scope)&.call).passages
            owed = [owed, left].min if left
          end
          with_ledger { |ledger| LongRuns.command_price(ledger, kind: kind, scope: scope, owed: owed) }
        end

        # Card, child, report — the one launch every detached kind shares.
        # +answered+: {command:, blocker:} for a start the owner's yes made
        # — the child is told to wait its turn behind +blocker+ (a live run
        # card) when one is in the way, and the report is the answer's
        # (#answered_report); false otherwise. +unasked+: the loop's start
        # the ask rule let through — the child is handed its limit
        # ("limit:SECONDS") for a transient guard.
        def launch(script:, args:, id:, price:, approval:, headline:, steps:, verdict:, census: nil, answered: false,
                   unasked: nil)
          log = @cards.log_path(id)
          @cards.prime!(id, started_by: @started_by, log: log, price_seconds: price.seconds, price_note: price.note,
                            approval: approval&.id)
          blocker = answered && answered[:blocker]
          @cards.note!(id, note: "waits behind #{LongRuns.describe(blocker)}") if blocker
          guard_arg = approval&.id || (unasked && "#{TRANSIENT}#{unasked.limit_seconds.round}")
          child_args = guard_arg ? [*args, guard_arg] : args
          child_args = [*child_args, WAIT_FLAG] if blocker
          pid = @spawner.call(script: script, args: child_args, log: log)
          settle!(pid, log, headline)
          return answered_report(approval, pid, price, log, answered) if answered

          @out.puts("#{headline} started (pid #{pid}) — #{steps}; run card #{id}")
          if census
            @out.puts("census: #{Nabu::Eta.commas(census.unembedded)} passage(s) unembedded at least " \
                      "(#{Nabu::Eta.commas(census.live)} live, #{Nabu::Eta.commas(census.embedded)} vectors)")
          end
          @out.puts("price: #{price.render}")
          @out.puts("under request #{approval.name}: up to #{approval.limits.render} in all") if approval
          if unasked
            @out.puts("not asked — #{unasked.decision.why}; stopped cleanly at its limit, " \
                      "#{Nabu::Eta.format_seconds(unasked.limit_seconds)}")
          end
          @out.puts("log: #{log}")
          @out.puts("stop: bin/nabu runs stop #{id}; watch: bin/nabu runs watch")
          verdict.notes.each { |note| @out.puts("note: #{note}") }
          pid
        end

        def settle!(pid, log, headline)
          return if DetachedSpawn.settled?(pid, alive: @alive, sleeper: @sleeper)

          tail = File.file?(log) ? File.readlines(log).last(8).join : ""
          raise Refused, "the #{headline.split.first} runner for #{headline.split.last} (pid #{pid}) exited at " \
                         "once — log tail:\n#{tail}"
        end

        # The answer's report (architecture §20): started — pid, command,
        # estimate, limit, log, the alarm — or queued behind a live run.
        def answered_report(record, pid, price, log, answered)
          if answered[:blocker]
            @out.puts("#{record.name}: answered yes — queued behind #{LongRuns.describe(answered[:blocker])}; it " \
                      "starts by itself when that ends (its limit is not spent while it waits)")
            @out.puts("log: #{log}")
            return pid
          end

          estimate = record.estimate_seconds ? "~#{Nabu::Eta.format_seconds(record.estimate_seconds)}" : price.render
          limit = record.limit_in_force ? Nabu::Eta.format_seconds(record.limit_in_force) : record.limits.render
          @out.puts("#{record.name}: started (pid #{pid}) — #{answered[:command]}; estimate #{estimate}, " \
                    "limit #{limit}")
          @out.puts("log: #{log}")
          answered_tail(record)
          unless begun?(record, pid)
            @out.puts("note: the run has not begun under #{record.name} yet — bin/nabu runs shows when it does")
          end
          pid
        end

        # Has the child begun its run under +record+ (a run entry of +pid+)
        # within BEGIN_WAIT seconds? The answer's "running" is read, not
        # assumed.
        def begun?(record, pid)
          (BEGIN_WAIT / DetachedSpawn::POLL).ceil.times do
            return true if @approvals.find(record.id)&.runs&.any? { |entry| entry.pid == pid }

            @sleeper.call(DetachedSpawn::POLL)
          end
          @approvals.find(record.id)&.runs&.any? { |entry| entry.pid == pid } || false
        end

        def answered_tail(record)
          @out.puts("the alarm rings when it ends; the outcome is written on the register " \
                    "(stop: bin/nabu no #{record.name})")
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
