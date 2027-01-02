# frozen_string_literal: true

# Nabu::CLI — the `nabu index` subcommand family (IndexCLI). Carved out of
# lib/nabu/cli.rb, the registry that loads it.
require "English"
require_relative "../ops/long_runs"

module Nabu
  # `nabu index` (P112-3): the fulltext-index operations surface.
  class IndexCLI < Thor
    include DurationFormat

    namespace "index"

    # The doctor's report tables, in display order.
    DOCTOR_TABLES = [
      Nabu::Store::Indexer::TABLE,
      Nabu::Store::Indexer::CJK_TABLE,
      Nabu::Store::Indexer::TRIGRAM_TABLE
    ].freeze

    desc "doctor", "Index health: fts5 segment/tombstone gauges + per-source freshness stamps"
    long_desc <<~HELP, wrap: false
      Reads each fts5 table's structure record (segment count against the
      hard cap of 2000 — the count that, reached, wedges all writes with a
      misleading "database or disk is full" — plus pages and the tombstone
      share deletemerge pressure builds) and the per-source freshness
      stamps (which catalog state each slice serves). --consolidate then
      runs the bounded incremental-merge loop on the passage tables and
      truncates the WAL — the same announced loop bulk slices run, callable
      standalone when the gauges warn.
    HELP
    option :consolidate, type: :boolean, default: false,
                         desc: "run the bounded merge loop on the fts tables, then checkpoint"
    option :deadline, type: :numeric, banner: "MINUTES",
                      desc: "--consolidate only: index-watcher kill deadline (0 = never kill)"
    def doctor
      config = Nabu::Config.load
      unless File.exist?(config.fulltext_path)
        say "index doctor: no fulltext index at #{config.fulltext_path} (fresh clone, or awaiting rebuild)"
        return
      end

      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: !options[:consolidate])
      begin
        report_runs(config)
        report_gauges(fulltext)
        report_lanes(fulltext, config)
        report_stamps(fulltext, config)
        report_stale(fulltext)
        report_deferred(fulltext, config)
        if options[:consolidate]
          supervise(config, label: "index doctor --consolidate", estimate: nil) do |tee|
            consolidate(fulltext, progress: tee.call(nil))
          end
        end
      ensure
        fulltext.disconnect
      end
    end

    desc "refresh SLUG...", "Refresh sources' fulltext slices (the index step a deferred sync skipped)"
    long_desc <<~HELP, wrap: false
      Runs the slice refresh for one or more registered sources — the
      same index step a sync runs inline, with the same announced stages
      and recorded stage timings. It works the DIFF between the catalog
      and the index's row-sha sidecar: only rows added, revised or
      withdrawn since the slice was last indexed are written, so a wave
      that only added documents appends and leaves the rest in place.
      --whole-slice rewrites every row of the slice instead (after a
      registry posture change the content hashes cannot see, such as a
      source's lemma tier). A source declared `index_policy:
      deferred` in config/sources/ (the paced-crawl citizens) loads its
      documents at sync time and skips the index; this command pays it,
      once per wave. Any source may be refreshed: a pending (crashed) or
      behind slice heals here too. `index doctor` lists the deferred
      sources and whether their slice is behind the catalog.

      Several slugs refresh as ONE WAVE: one preflight, one supervised
      writer, and — when the rows the wave's slices delete from the
      index together pass the rewrite ceiling (1M) — ONE passages_fts
      shadow pass for all of them, instead of one full-corpus pass per
      source. A slice that deletes nothing (a new source) appends without
      any shadow. Name every deferred source due in the same command.

      The preflight forecasts the run's passages_fts write before the
      writer starts and prices it by its rows: the append or rewrite at
      the ledger's per-row pace (else a conservative floor, said so), and
      a shadow pass as its own stage (fts_shadow, from the ledger, else a
      conservative floor from the shadow's size, said UNPRICED). A
      refresh whose total is past the inline budget (~15m) proceeds when
      you typed it at a terminal — it prints the price and "longer than
      the inline budget — running; Ctrl-C stops it and `bin/nabu index
      refresh SLUG` continues" — and off a terminal (a detached run, a
      script) refuses up front, asking for --accept-long. A heal — every
      named slice pending (a killed or crashed index step) — is never
      refused for length. A typed --deadline that cannot cover the
      forecast refuses everywhere: leave it off.

      The index watcher kills the writer only when it is STALLED — no
      progress tick, no write to the index file or its WAL, no CPU, for
      30 minutes; a slow writer past its estimate earns an OVERRUN line,
      never a kill. --deadline N adds a wall-clock kill (your choice);
      --deadline 0 disables every kill.

      --document URN (repeatable; one source only) re-derives exactly the
      named documents' rows in every lane, whatever the sidecar says —
      for a lane that missed a change the main index already holds (a
      passage restaged to another language before the cjk bigram lane
      took a sync's delta). It costs the documents' own passages.

      Examples:
        nabu index refresh ndl-kotenseki
        nabu index refresh ndl-kotenseki wellcome pleias-french-books
        nabu index refresh cbeta --document urn:nabu:cbeta:T49n2039
    HELP
    option :deadline, type: :numeric, banner: "MINUTES",
                      desc: "Wall-clock kill (default none: only a writer stalled 30m is killed; 0 = never kill)"
    option :accept_long, type: :boolean, default: false,
                         desc: "Run past the inline budget (~15m) off a terminal; at a terminal it runs anyway"
    option :whole_slice, type: :boolean, default: false,
                         desc: "Rewrite every row of each slice instead of the catalog-vs-sidecar diff"
    option :document, type: :string, repeatable: true, banner: "URN",
                      desc: "Re-derive exactly this document's rows in every lane (repeatable; one source)"
    def refresh(*slugs)
      raise Thor::Error, "index refresh: name at least one source" if slugs.empty?

      slugs = slugs.uniq
      documents = Array(options[:document]).flatten
      if documents.any? && slugs.size > 1
        raise Thor::Error, "index refresh: --document names the documents of ONE source — name one slug"
      end
      if documents.any? && options[:whole_slice]
        raise Thor::Error, "index refresh: --document and --whole-slice are two grains — choose one"
      end

      config = Nabu::Config.load
      registry = Nabu::SourceRegistry.load(config.sources_path)
      unknown = slugs.find { |slug| registry[slug].nil? }
      if unknown
        raise Thor::Error, "index refresh: unknown source #{unknown.inspect} — " \
                           "known sources: #{registry.slugs.join(', ')}"
      end
      unless File.exist?(config.catalog_path)
        raise Thor::Error, "index refresh: no catalog at #{config.catalog_path} — " \
                           "run bin/nabu sync #{slugs.first} first"
      end
      scope = slugs.join(",")
      admit_long_command!(config, kind: "index", scope: scope, label: "index refresh")

      # The proportionality law's preflight (Nabu::IndexPreflight): the
      # plan prints and a long one refuses BEFORE any db is opened for
      # writing. The forecast shadow build (read-only handles) is priced
      # as its own stage, and its seconds join the watcher's estimate —
      # the refreshed slices are the delta, the shadow the whole index.
      # A not-incremental-ready index is priced as the full-rebuild
      # fallback it will take (IndexPreflight's fallback note). A HEAL —
      # every named slice pending (a killed or crashed index step) — still
      # prints its price but is never refused for length: the one command
      # a failure line names must work as typed (IndexPreflight's heal note).
      forecast = fts_forecast(config, slugs, documents: documents)
      space = -> { Nabu::Ops::SpaceForecast.check_shadow!(fulltext_path: config.fulltext_path) }
      priced = Nabu::IndexPreflight.gate!(history_path: config.history_path, slugs: slugs,
                                          accept_long: options[:accept_long], heal: heal?(config, slugs),
                                          shadows: forecast.shadows, writes: forecast.writes,
                                          deadline_minutes: options[:deadline],
                                          fallback: rebuild_fallback?(config), attended: Nabu::IndexPreflight.attended?,
                                          space: space)
      card = Nabu::Ops::LongRuns::CommandCard.open(kind: "index", scope: scope, local_dir: config.local_dir,
                                                   **refresh_price(config, slugs, priced))
      result = if slugs.one?
                 run_refresh(config, registry, slugs.first, priced: priced, documents: documents)
               else
                 run_wave_refresh(config, registry, slugs, priced: priced)
               end
      card.done!(result)
    rescue Nabu::Error => e
      raise Thor::Error, "index refresh: #{e.message}"
    ensure
      card&.close!($ERROR_INFO)
    end

    desc "maintain", "The maintenance rail: stale-aggregate recomputes, merge consolidation, WAL truncation"
    long_desc <<~HELP, wrap: false
      Runs ALL corpus-scale index work the sync path no longer pays inline
      (the proportionality law, docs/architecture.md §1), in one
      announced, ledgered run under the index watcher:

        1. every stale aggregate `index doctor` lists is recomputed and its
           flag cleared (char postings per source, the reflex closure, the
           corpus lemma census);
        2. every fts5 table's merge debt is consolidated in bounded chunks
           until the engine reports no work (the debt a sync only probes
           and reports as "run nabu index maintain");
        3. the WAL is truncated;
        4. the structure gauges are reported before and after.

      Resumable: a killed run leaves exactly its unfinished flags and the
      merge state it reached — the next run continues there. Fire it
      between phases (or from cron); the index watcher kills it only when
      stalled (30 minutes with no progress of any kind), never for running
      past the ledger's estimate of the last run.

      Examples:
        nabu index maintain
        nabu index maintain --deadline 0
    HELP
    option :deadline, type: :numeric, banner: "MINUTES",
                      desc: "Wall-clock kill (default none: only a writer stalled 30m is killed; 0 = never kill)"
    def maintain
      config = Nabu::Config.load
      unless File.exist?(config.fulltext_path)
        say "index maintain: no fulltext index at #{config.fulltext_path} — nothing to maintain"
        return
      end
      unless File.exist?(config.catalog_path)
        raise Thor::Error, "index maintain: no catalog at #{config.catalog_path} — recomputes read it"
      end

      admit_long_command!(config, kind: "maintain", scope: "corpus", label: "index maintain")

      run_maintain(config)
    rescue Nabu::Error => e
      raise Thor::Error, "index maintain: #{e.message.delete_prefix('index maintain: ')}"
    end

    no_commands do
      def run_maintain(config)
        ledger = Nabu::Store::Ledger.open!(config.history_path)
        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        narrator = Nabu::CLI.new
        estimate = Nabu::IndexWatcher.ledger_estimate(ledger, kind: Nabu::Store::IndexMaintenance::KIND)
        card = Nabu::Ops::LongRuns::CommandCard.open(
          kind: "maintain", scope: "corpus", local_dir: config.local_dir, price_seconds: estimate,
          price_note: ("ledger: the last index maintain run" if estimate)
        )
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        report = supervise(config, label: "index maintain", estimate: estimate) do |tee|
          Nabu::Store::IndexMaintenance.run!(catalog: catalog, fulltext: fulltext, ledger: ledger,
                                             progress: tee.call(narrator.progress_reporter))
        end
        narrator.finish_progress
        # A stale lemma_forms recompute drops and re-derives the table bare;
        # its form-keyed read index (Query::LemmaFormIndex) follows.
        say "  lemma form index: #{Nabu::Query::LemmaFormIndex.ensure!(fulltext)}"
        aux = Nabu::Store::IndexMaintenance.checkpoint_aux!(
          Nabu::Store::IndexMaintenance.aux_wal_paths(config),
          progress: narrator.progress_reporter
        )
        card.done!(print_maintain(report, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, aux: aux))
      ensure
        card&.close!($ERROR_INFO)
        fulltext&.disconnect
        catalog&.disconnect
        ledger&.disconnect
      end

      # Prints the report; returns its headline (the run card's result line).
      def print_maintain(report, seconds, aux: {})
        recomputed = report.recomputed.empty? ? "no stale aggregates" : "recomputed #{report.recomputed.join(', ')}"
        headline = "index maintain: #{recomputed}; #{report.merge_chunks} merge chunks; WAL truncated " \
                   "(#{format_duration(seconds)})"
        say headline
        report.gauges_after.each do |table, gauges|
          was = report.gauges_before[table]
          say "  #{table}: #{"#{was[:segments]} → " if was}#{gauges[:segments]} segments · " \
              "tombstones #{gauges[:tombstone_pages]} (#{format('%.1f%%', gauges[:tombstone_share] * 100)})"
        end
        aux.each do |label, row|
          state = if row[:busy].positive?
                    "reader pinning — #{[row[:log] - row[:checkpointed],
                                         0].max} frames remain"
                  else
                    "truncated"
                  end
          say "  #{label} WAL: #{state}"
        end
        headline
      end

      # The stale-aggregate flags (Store::StaleAggregates): what the
      # maintenance rail owes, oldest first.
      def report_stale(fulltext)
        flags = Nabu::Store::StaleAggregates.all(fulltext)
        return say "stale aggregates: none" if flags.empty?

        say "stale aggregates (nabu index maintain recomputes):"
        flags.each do |flag|
          say "  ⚠ #{flag[:aggregate]} (#{flag[:scope]}) since #{flag[:marked_at]} — #{flag[:reason]}"
        end
      end

      # The refresh's predicted passages_fts writes — each member's write
      # unit and its rows, and the shadow builds (Store::Indexer.fts_forecasts)
      # — read through short read-only handles before the writer opens, on
      # the grain the run will take (the sidecar diff unless --whole-slice);
      # none without an index. The history ledger rides along so the
      # write-path classifier's ledger-priced rewrite-vs-shadow flip is
      # forecast as the run will decide it.
      def fts_forecast(config, slugs, documents: [])
        none = Nabu::Store::Indexer::FtsForecast.new(shadows: [], writes: {})
        return none unless File.exist?(config.fulltext_path)

        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
        ledger = Nabu::Store.connect(config.history_path, readonly: true) if File.exist?(config.history_path)
        Nabu::Store::Indexer.fts_forecasts(catalog: catalog, fulltext: fulltext, slugs: slugs, ledger: ledger,
                                           diff: !options[:whole_slice], documents: documents)
      ensure
        ledger&.disconnect
        fulltext&.disconnect
        catalog&.disconnect
      end

      # Whether this refresh is a HEAL: every named slice pending (the
      # marker a killed or crashed index step leaves), read through a
      # short read-only handle before the writer opens.
      def heal?(config, slugs)
        return false unless File.exist?(config.fulltext_path)

        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
        slugs.all? { |slug| Nabu::Store::Indexer.slice_pending?(fulltext, slug) }
      ensure
        fulltext&.disconnect
      end

      # Whether the refresh will take the full-rebuild fallback
      # (Store::Indexer.incremental_ready? false — or no index file at
      # all), read through a short read-only handle before the writer opens.
      def rebuild_fallback?(config)
        return true unless File.exist?(config.fulltext_path)

        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
        !Nabu::Store::Indexer.incremental_ready?(fulltext)
      ensure
        fulltext&.disconnect
      end

      # The overlap table at the command's start (Ops::RunAdmission over
      # the live run cards): a refusal is the table's one line, exit 1.
      def admit_long_command!(config, kind:, scope:, label:)
        line = Nabu::Ops::LongRuns.refusal(kind: kind, scope: scope, local_dir: config.local_dir, label: label)
        raise Thor::Error, line if line
      end

      # The refresh's run-card price: the watcher's own estimate (slices +
      # the write units priced by their rows + the priced shadow/fallback),
      # read through a short read-only ledger handle; unpriced on a box
      # with no history.
      def refresh_price(config, slugs, priced)
        ledger = Nabu::Store.connect(config.history_path, readonly: true) if File.exist?(config.history_path)
        seconds = Nabu::IndexPreflight.refresh_estimate(ledger, scopes: slugs + ["corpus"], priced: priced)
        note = "ledger: slice stages + write units scaled by their rows + forecast shadow/fallback" if seconds
        { price_seconds: seconds, price_note: note }
      ensure
        ledger&.disconnect
      end

      # The refresh rides SyncRunner#index_entry (the sync path's own
      # reindex! wiring) and the main CLI's progress reporter, so the
      # stages read exactly as they do inside a sync.
      def run_refresh(config, registry, slug, priced: [], documents: [])
        Nabu::Store.assert_writable!(config.catalog_path)
        ledger = Nabu::Store::Ledger.open!(config.history_path)
        catalog = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.setup!(catalog)
        runner = Nabu::SyncRunner.new(config: config, registry: registry, db: catalog, ledger: ledger)
        narrator = Nabu::CLI.new
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        estimate = Nabu::IndexPreflight.refresh_estimate(ledger, scopes: [slug, "corpus"], priced: priced)
        indexed = supervise(config, label: "index refresh #{slug}", estimate: estimate, slug: slug) do |tee|
          runner.index_entry(slug, progress: tee.call(narrator.progress_reporter), whole_slice: options[:whole_slice],
                                   documents: documents)
        end
        narrator.finish_progress
        seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        line = "index refresh: #{slug} — indexed #{indexed} passages (#{format_duration(seconds)})"
        say line
        line
      ensure
        catalog&.disconnect
        ledger&.disconnect
      end

      # The wave (several slugs): one supervised writer over
      # SyncRunner#index_entries — Store::Indexer.refresh_sources!, so a
      # shadow-classified passages_fts write is ONE shadow pass for the wave.
      # The estimate spans every member; the watcher's hygiene leaves
      # every member pending if the writer dies.
      def run_wave_refresh(config, registry, slugs, priced: [])
        Nabu::Store.assert_writable!(config.catalog_path)
        ledger = Nabu::Store::Ledger.open!(config.history_path)
        catalog = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.setup!(catalog)
        runner = Nabu::SyncRunner.new(config: config, registry: registry, db: catalog, ledger: ledger)
        narrator = Nabu::CLI.new
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        scopes = slugs + ["corpus"]
        estimate = Nabu::IndexPreflight.refresh_estimate(ledger, scopes: scopes, priced: priced)
        counts = supervise(config, label: "index refresh #{slugs.join(' ')}", estimate: estimate,
                                   slug: slugs) do |tee|
          runner.index_entries(slugs, progress: tee.call(narrator.progress_reporter),
                                      whole_slice: options[:whole_slice])
        end
        narrator.finish_progress
        seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        counts.each { |slug, indexed| say "index refresh: #{slug} — indexed #{indexed} passages" }
        line = "index refresh: wave of #{slugs.size} sources (#{slugs.join(', ')}) — indexed " \
               "#{counts.values.sum} passages (#{format_duration(seconds)})"
        say line
        line
      ensure
        catalog&.disconnect
        ledger&.disconnect
      end

      # The index watcher over this command's writes (Nabu::IndexWatcher —
      # the CLI class's supervised_index_write, for this Thor class): the
      # stall kill by default, a wall-clock kill only on --deadline N.
      def supervise(config, label:, estimate:, slug: nil, &)
        deadline = Nabu::IndexWatcher.deadline_for(override_minutes: options[:deadline])
        stall_kill = Nabu::IndexWatcher.stall_kill_for(override_minutes: options[:deadline])
        if deadline || $stderr.tty?
          warn Nabu::IndexWatcher.arming_line(deadline: deadline, estimate: estimate, stall_kill: stall_kill)
        end
        Nabu::IndexWatcher.supervise(label: label, fulltext_path: config.fulltext_path, deadline: deadline,
                                     stall_kill: stall_kill, estimate: estimate, slug: slug, &)
      end

      # P168: the index_policy: deferred sources and whether each slice
      # is behind the catalog (the P111-1b probe) — a deferred wave with
      # no freshness stamp (the first wave after a full rebuild) would
      # otherwise read as "everything fresh". Silent when none declared.
      def report_deferred(fulltext, config)
        deferred = Nabu::SourceRegistry.load(config.sources_path).each_source.select(&:index_deferred?)
        return if deferred.empty? || !File.exist?(config.catalog_path)

        say "deferred-index sources (index_policy: deferred):"
        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        begin
          deferred.map(&:slug).sort.each do |slug|
            behind = Nabu::Store::Indexer.slice_behind?(fulltext, catalog, slug)
            say(behind ? "  #{slug}: BEHIND the catalog — run bin/nabu index refresh #{slug}" : "  #{slug}: current")
          end
        ensure
          catalog.disconnect
        end
      end

      def report_gauges(fulltext)
        say "fts5 structure (segment hard cap 2000):"
        DOCTOR_TABLES.each do |table|
          gauges = Nabu::Store::FtsStructure.gauges(fulltext, table)
          next say "  #{table}: absent" if gauges.nil?

          share = format("%.1f%%", gauges[:tombstone_share] * 100)
          say "  #{table}: #{gauges[:segments]} segments / #{gauges[:levels]} levels · " \
              "#{gauges[:pages]} pages · tombstones #{gauges[:tombstone_pages]} (#{share})" \
              "#{segment_flag(gauges[:segments])}"
        end
      end

      # The run-health lines (the dead-row sweep + an unfinished rebuild —
      # RebuildRuns.health_lines, shared with `nabu status`). The
      # doctor is the place a partial index gets diagnosed, so it opens
      # the ledger for writing (migrating it forward) when one exists.
      def report_runs(config)
        return unless File.exist?(config.history_path)

        ledger = Nabu::Store::Ledger.open!(config.history_path)
        Nabu::Store::RebuildRuns.health_lines(ledger).each { |line| say line }
        alarms = Nabu::Store::BackupRuns.watched_alarms(ledger, target: config.backup_target,
                                                                transfer_target: config.transfer_target)
        alarms.each { |alarm| say alarm.line }
        # The space forecast: free disk against the largest whole-library
        # pass (the whole-index shadow, a full rebuild).
        space = Nabu::Ops::SpaceForecast.verdict(config: config, ledger: ledger).line
        say space if space
        # The forecast check: each index write's printed forecast against
        # its measured time, a miss past 5x either way flagged.
        Nabu::Store::StageTimings.forecast_lines(ledger).each { |line| say line }
      ensure
        ledger&.disconnect
      end

      # The lane-coverage check (Store::LaneCoverage — the Nov 2026
      # crash-loss incident): config flags vs built scope vs rows, every
      # disagreement a ⚠ line. Needs the catalog for the row probes; a
      # box without one says so instead of guessing.
      def report_lanes(fulltext, config)
        say "lane coverage (config flags vs built scope vs rows):"
        unless File.exist?(config.catalog_path)
          return say "  (no catalog at #{config.catalog_path} — row probes skipped)"
        end

        registry = Nabu::SourceRegistry.load(config.sources_path)
        catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
        begin
          lanes = { cjk: [Nabu::Store::Indexer::CJK_SCOPE_TABLE, registry.cjk_slugs],
                    trigram: [Nabu::Store::Indexer::TRIGRAM_SCOPE_TABLE, registry.fuzzy_slugs] }
          lanes.each do |lane, (scope_table, flags)|
            summary = Nabu::Store::LaneCoverage.summary(fulltext, scope_table, flags)
            say "  #{lane}: #{summary || 'absent'}"
          end
          findings = Nabu::Store::LaneCoverage.findings(catalog: catalog, fulltext: fulltext,
                                                        cjk_slugs: registry.cjk_slugs,
                                                        fuzzy_slugs: registry.fuzzy_slugs)
          findings.each { |finding| say "  ⚠ #{finding.lane}: #{finding.message}" }
          say "  every flagged source is built and has rows" if findings.empty?
          say "  #{meaning_lane_line(fulltext, catalog)}"
        ensure
          catalog.disconnect
        end
      end

      # The meaning lane (Store::MeaningIndex, `define --meaning`): its built
      # scope against the catalog's dictionary-bearing sources — two small
      # reads (the scope table, the sources holding a dictionary).
      def meaning_lane_line(fulltext, catalog)
        index = Nabu::Store::MeaningIndex
        unless index.built?(fulltext)
          return "meaning: absent — define --meaning needs --lang until it is built " \
                 "(the next nabu rebuild, or bundle exec rake index:meaning)"
        end

        scope = fulltext[index::SCOPE_TABLE]
        line = "meaning: #{scope.count} sources · #{scope.sum(:dictionaries).to_i} dictionaries · " \
               "#{scope.sum(:entries).to_i} entries in the built scope"
        missing = index.dictionary_sources(catalog).map(&:first) - index.scope_slugs(fulltext)
        return line if missing.empty?

        "#{line}\n  ⚠ meaning: #{missing.size} dictionary source(s) not in the built scope " \
          "(#{missing.first(5).join(', ')}#{', …' if missing.size > 5}) — bin/nabu index refresh SLUG adds one"
      end

      def segment_flag(segments)
        return "  ⚠ ANOMALY (≥#{Nabu::Store::FtsStructure::SEGMENT_ANOMALY})" if
          segments >= Nabu::Store::FtsStructure::SEGMENT_ANOMALY
        return "  ⚠ warn (≥#{Nabu::Store::FtsStructure::SEGMENT_WARN})" if
          segments >= Nabu::Store::FtsStructure::SEGMENT_WARN

        ""
      end

      def report_stamps(fulltext, config)
        stamps = Nabu::Store::Indexer.slice_stamps(fulltext)
        return say "freshness stamps: none (everything fresh from the last full rebuild)" if stamps.empty?

        say "freshness stamps (catalog state each slice serves):"
        catalog = File.exist?(config.catalog_path) ? Nabu::Store.connect(config.catalog_path, readonly: true) : nil
        begin
          stamps.sort.each { |slug, stamp| say "  #{stamp_line(slug, stamp, catalog)}" }
        ensure
          catalog&.disconnect
        end
      end

      def stamp_line(slug, stamp, catalog)
        if stamp[:finished_at].nil?
          return "#{slug}: PENDING since #{stamp[:started_at]} (killed or crashed refresh — heal: " \
                 "#{Nabu::IndexWatcher.heal_command(slug)})"
        end
        return "#{slug}: finished #{stamp[:finished_at]} (pre-stamp row, no state claim)" if
          stamp[:live_rows].nil?

        line = "#{slug}: #{stamp[:live_rows]} rows @ #{stamp[:finished_at]}"
        return line unless catalog

        live, max_id = catalog_slice_state(catalog, slug)
        fresh = live == stamp[:live_rows] && max_id == stamp[:max_passage_id]
        "#{line}#{fresh ? ' · fresh' : "  ⚠ STALE (catalog holds #{live})"}"
      end

      # The catalog state a slice must match: [live passages, newest live
      # passage id], from RECORDED state — the write-time count in
      # source_aggregates (moved by the loader in the same transaction as
      # the rows, the source_stats census rules) and the index-only newest
      # live id. Counting every passage of every stamped source cost about
      # 75 s on the live library. A catalog predating the aggregates table,
      # or a source without a row there, counts live.
      def catalog_slice_state(catalog, slug)
        source_id = catalog[:sources].where(slug: slug).get(:id)
        recorded = source_id && Nabu::Store::SourceAggregates.recorded_passages(catalog, source_id)
        return Nabu::Store::Indexer.source_live_stats(catalog, slug) if recorded.nil?

        [recorded, Nabu::Store::Indexer.source_max_live_passage_id(catalog, slug)]
      end

      def consolidate(fulltext, progress: nil)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        chunks = [Nabu::Store::Indexer::TABLE, Nabu::Store::Indexer::CJK_TABLE].sum do |table|
          next 0 unless fulltext.table_exists?(table)

          say "consolidating #{table}…"
          Nabu::Store::Indexer.consolidate_merges!(fulltext, table, progress: progress)
        end
        seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        say "consolidated: #{chunks} merge chunks, WAL truncated (#{format_duration(seconds)})"
        report_gauges(fulltext)
      end
    end
  end
end
