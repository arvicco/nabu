# frozen_string_literal: true

require_relative "duration_format"

module Nabu
  # The preflight gate — the proportionality law's TOOL-side enforcement
  # (architecture §1; the incrementality review, R1).
  #
  # == Why a gate, and why here
  #
  # Every hours-class incident of 2026-11 was SIZEABLE in advance: the
  # history ledger's stage_timings already held the last run's wall time
  # for each index stage, and the duty to read them before firing lived
  # only in session discipline — which failed, twice. So the duty moves
  # into the tool, at the one moment it cannot be skipped: a command about
  # to run inline index work (sync, index refresh) prints its STAGE PLAN —
  # each index stage the refresh runs with its latest ledger time — BEFORE
  # it touches the db, and REFUSES a predicted inline total past
  # BUDGET_SECONDS unless the owner passes --accept-long. Past the budget
  # the work belongs on the maintenance rail or the owner's word, never
  # silently inline.
  #
  # == What the plan reads
  #
  # The refresh's own timed stages (IndexWatcher::REFRESH_STAGES —
  # index_slice / postings_swaps / fts_merge / reflex_closure, all under
  # the source's scope), the LATEST row of each (the ledger's
  # governing-row convention). The closure's older "corpus"-scoped rows
  # timed the corpus-wide closure the sync path no longer runs, so they
  # are deliberately not read. Prediction is honest about its basis: a
  # source with no history plans nothing and passes (first run — no
  # estimate; refusing every first sync would make the gate a wall), and
  # the plan never invents stages it has no row for.
  #
  # == The shadow build: delta-engaged is not delta-priced
  #
  # A sync's shadow build (Indexer's above-budget path) is an arrival
  # event that fires on the load's size, which the sync preflight —
  # running before the load — cannot know; it is priced at its decision,
  # after the parse, where an unattended sync without --allow-whole-index
  # holds it (SyncRunner::IndexHeld; gate!'s until_parsed note) and an
  # attended one prints the price and runs it. An `index refresh` is different: its load already landed, so
  # the shadow is PREDICTABLE (Indexer.fts_shadow_forecasts reads the
  # state the run decides on), and it must be — the refreshed slices are
  # the delta, but the shadow is the whole index (MEASURED 2026-11-21: a
  # wave whose slices priced ~13m ran an hour-long ~95M-row shadow build,
  # the fts governor consolidating the fresh shadow inside it; the
  # watcher's slice-priced deadline killed it three times, and every kill
  # discarded the whole build — kill + retry restarted from zero). So
  # the refresh hands its forecast to gate!, which prices each predicted
  # build as its own stage, "fts_shadow" — the latest fts_shadow row of
  # ANY scope (the cost is the shadow's size, not whose refresh triggered
  # it), scaled by the rows it recorded when it recorded them; with no
  # row at all, a conservative floor from the forecast's row count
  # (SHADOW_FLOOR_ROWS_PER_SECOND) — and returns the priced stages so the
  # watcher's estimate (its OVERRUN basis; the watcher kills only a
  # stalled writer) covers slices + shadow together. And it refuses up
  # front (check_shadow!) whenever a typed --deadline would land inside
  # the stage or the run is long and unaccepted, naming the stage, its
  # price, and the flags that proceed — except a heal (the heal note).
  #
  # == The full-rebuild fallback
  #
  # A refresh against a fulltext that is not incremental-ready (a table
  # missing, or one predating its current shape — Indexer.incremental_ready?)
  # does not refresh a slice at all: it falls back to Indexer.rebuild!,
  # the WHOLE index (~4h13m on the live corpus). That path is as
  # predictable as the shadow, so the caller says so (+fallback+) and the
  # gate prices it as its own stage, "index_rebuild" — the summed latest
  # rows of the rebuild's corpus index stages (Eta.for_stages over
  # Rebuild::INDEX_ETA_STAGES, the read the rebuild's own banner
  # carries). It refuses on the shadow's terms (check_fallback!): past the
  # budget without --accept-long, or an explicit --deadline that cannot
  # cover it. With no rebuild history it announces "first run — no
  # estimate" and proceeds (a fresh box's first sync builds the index this
  # way; refusing it would make the gate a wall).
  module IndexPreflight
    extend DurationFormat

    # The inline budget: past ~15 minutes of predicted index work, a run
    # is a scheduled event, not a sync side-effect (the cost law's ~15-min
    # heavy line, architecture §1, applied per run).
    BUDGET_SECONDS = 15 * 60

    # +ledgered+/+basis+ describe a PRICED stage (the forecast shadow):
    # whether a ledger row priced it, and the one-clause account of how.
    Stage = Data.define(:scope, :stage, :seconds, :ledgered, :basis) do
      def initialize(scope:, stage:, seconds:, ledgered: true, basis: nil) = super
    end

    # The forecast shadow's ledger stage (Indexer's timed fts_shadow).
    SHADOW_STAGE = "fts_shadow"

    # The full-rebuild fallback's priced stage (the fallback note).
    FALLBACK_STAGE = "index_rebuild"

    # The first-run floor for a shadow build with no ledger row: rows per
    # second, deliberately slow. MEASURED: the clean 2026-11-22 wave wrote
    # a ~95M-row shadow in about an hour on a quiet box (its 73m33s less
    # the ~13m its slices priced — ~26k rows/s);
    # the floor sits well under that so contention (a parallel suite
    # shared the box at one of the kills) cannot outrun it.
    SHADOW_FLOOR_ROWS_PER_SECOND = 15_000

    # The least an explicit --deadline may be against a forecast shadow:
    # COVER_MARGIN × the priced total, in whole minutes rounded up. A
    # deadline merely above the estimate is no cover — MEASURED: a 75m
    # deadline against a run whose clean quiet-box wall was 73m33s still
    # died at the deadline, the box shared with a parallel test suite.
    # Contention is the margin's job; the 2.5× the refusal suggests
    # (IndexWatcher::DEADLINE_FACTOR) stays the comfortable value.
    COVER_MARGIN = 1.25

    # +total+ is nil when nothing was planned (no history).
    # +until_parsed+ (the sync preflight — until_parsed note): the slice
    # stage is the last run's, unscaled, and the plan says so.
    Plan = Data.define(:slug, :stages, :until_parsed) do
      def initialize(slug:, stages:, until_parsed: false) = super

      def total = stages.empty? ? nil : stages.sum(&:seconds)
    end

    # The refusal: a Nabu::Error, so every CLI surface prints it as one
    # clean sentence and exits 1.
    class Refused < Nabu::Error; end

    module_function

    # Whether a person typed the command: stdin and stderr both a terminal
    # (gate!'s attended note). The IO pair is injectable for the suite.
    def attended?(stdin: $stdin, stderr: $stderr) = stdin.tty? && stderr.tty?

    # The CLI's one call: read the plan for each of +slugs+ through a
    # short read-only ledger handle (no ledger = a fresh box = no
    # history), print every plan to +out+, then refuse the first one past
    # the budget. Runs before the command opens the catalog or the index
    # for writing (the shadow forecast reads them through read-only handles).
    #
    # +shadows+ (Indexer::ShadowForecast list — `index refresh` only) are
    # priced as stages of their own, printed with the plans, and checked
    # against +deadline_minutes+ (the command's --deadline; nil = none)
    # by check_shadow!. +fallback+ (the fallback note): the run will take
    # the full-rebuild fallback — priced, printed and checked
    # (check_fallback!) as the "index_rebuild" stage. Returns the priced
    # stages (shadows, then the fallback; empty without either), whose
    # seconds the caller adds to the watcher's estimate.
    #
    # +writes+ ({ slug => Indexer::FtsWritePath } — Indexer.fts_write_forecasts,
    # `index refresh` only) names each member's passages_fts write unit
    # and its rows; the plan prices that unit BY ITS ROWS (price_write)
    # instead of repeating the slice stage's last run, and the priced
    # units join the returned stages so the watcher's estimate
    # (refresh_estimate — the OVERRUN basis) covers the run it fronts.
    #
    # == The heal: never refused for length
    #
    # +heal+ (`index refresh` over slices that are ALL pending — the marker
    # a killed or crashed index step leaves) prints the plan like any run
    # but is never refused for being long: the failure line of a dead
    # index step names `bin/nabu index refresh SLUG` as THE command that
    # heals it, and that command must work as typed — a refusal asking
    # for --accept-long or --deadline would hand the operator a chore for
    # work the index already owes (2026-12-08). The run is supervised by
    # the watcher's stall kill, which never kills a writer making
    # progress, so the price is information, not a hazard. Only a typed
    # --deadline that cannot cover the forecast still refuses: the
    # operator's own flag would kill the run inside its stage.
    #
    # == Attended: a person at the terminal is not refused for length
    #
    # +attended+ (attended? — stdin and stderr both a terminal: a person
    # typed the command) turns the inline-budget refusal into one line —
    # "longer than the inline budget — running; Ctrl-C stops it and
    # `bin/nabu index refresh SLUG` continues" — and proceeds: the person
    # watching the price print is the acceptance, and the interrupted run
    # leaves a pending slice that command heals. Off a terminal (a
    # detached run, a script, an agent) the refusal stands: an unattended
    # long pass must be asked for with --accept-long.
    #
    # == Until parsed: a sync's index work has no price before its parse
    #
    # +until_parsed+ (the sync preflight): MEASURED 2026-12-12 — a re-sync
    # 1,602 upstream commits behind printed its index slice at 34 s, the
    # slice's LAST run, unscaled; after the parse its rewrite passed the
    # ceiling and the writer took the whole-index shadow (~70 min). A
    # sync's changed rows are unknown before its fetch and parse (nothing
    # on this box counts what upstream moved), so its plan prints the
    # slice as "unknown until parsed" and the header says the stages are
    # the last run's, not a price. The budget refusal still reads their
    # sum — conservatively, worded as the last run's. The whole-index
    # shadow itself is held at its decision, after the parse
    # (SyncRunner::IndexHeld).
    #
    # == The whole-index path, said before the fetch
    #
    # +whole_slices+ ({ slug => Indexer::LoadForecast or nil } —
    # whole_slice_forecasts, the sync preflight): MEASURED 2026-12-20 — the
    # Oracc sync's plan printed ~32 minutes of index work, then after the
    # parse the index step took the whole-index shadow (~91 minutes) and
    # held it. A source that loads a dictionary lane rewrites its WHOLE
    # slice on every sync (SyncRunner#reindex_delta: no delta grain, no
    # sidecar diff), so its write path does not wait for the parse: the
    # classifier the index step runs (Indexer.fts_write_path) decides it
    # from the slice the index holds now. When that is the shadow, one
    # line says so with the shadow's price — information, never a
    # refusal: the step itself holds the shadow at its decision when
    # unattended without --allow-whole-index.
    def gate!(history_path:, slugs:, accept_long:, out: $stderr, shadows: [], deadline_minutes: nil,
              fallback: false, writes: {}, heal: false, attended: false, until_parsed: false, space: nil,
              whole_slices: {})
      return [] if slugs.empty?

      ledger = Store.connect(history_path, readonly: true) if File.exist?(history_path)
      plans = slugs.map { |slug| plan(ledger, slug: slug, write: writes[slug], until_parsed: until_parsed) }
      priced = shadows.map { |forecast| price_shadow(ledger, forecast) }
      rebuild = price_fallback(ledger) if fallback
      # Every plan prints before the first refusal: the owner sees the
      # whole batch's cost, not just the stage that tripped.
      out.puts(plans.flat_map { |each_plan| lines(each_plan) }) if plans.any?(&:total)
      likely = whole_slices.filter_map { |slug, forecast| whole_slice_line(ledger, slug, forecast) }
      out.puts(likely) unless likely.empty?
      out.puts(shadows.zip(priced).map { |forecast, stage| shadow_line(forecast, stage) }) unless priced.empty?
      out.puts(fallback_line(rebuild)) if rebuild
      # The space preflight (Ops::SpaceForecast): a whole-index pass — the
      # forecast shadow or the full-rebuild fallback — writes the index a
      # second time before the first goes; +space+ refuses when the disk
      # cannot hold it. Never waived by --accept-long or a heal: a full
      # disk mid-build loses the whole pass.
      space&.call if shadows.any? || fallback
      if heal
        out.puts("index preflight: heal — #{slugs.join(', ')} pending (a killed or crashed index step); a heal " \
                 "is never refused for length, the price above is information")
      end
      long_ok = accept_long || heal
      if !long_ok && attended && past_budget?(plans, priced, rebuild)
        out.puts("index preflight: longer than the #{format_duration(BUDGET_SECONDS)} inline budget — running; " \
                 "Ctrl-C stops it and `#{IndexWatcher.heal_command(slugs)}` continues")
        long_ok = true
      end
      check_fallback!(rebuild, accept_long: long_ok, deadline_minutes: deadline_minutes) if rebuild
      check_shadow!(plans, shadows, priced, accept_long: long_ok, deadline_minutes: deadline_minutes)
      plans.each { |each_plan| check!(each_plan, accept_long: long_ok) }
      units = plans.flat_map { |each_plan| each_plan.stages.select { |stage| UNIT_STAGES.value?(stage.stage) } }
      priced + units + [rebuild].compact
    ensure
      ledger&.disconnect
    end

    # The forecasts behind gate!'s +whole_slices+ (the whole-index note):
    # for each of +slugs+ (the dictionary-lane sources about to sync), the
    # index step's decision over its WHOLE slice as the index holds it now
    # — Indexer.fts_load_forecast on the whole-slice grain, nothing added
    # (the parse's own additions are unknown here, so the forecast is the
    # floor of what the step will write). The quick read: no shadow
    # readiness walk (65 s on the live library), the shadow's rows from
    # the index's own row total — a preflight must not cost a minute.
    # Read-only handles; a slug whose index takes no incremental step maps
    # to nil.
    def whole_slice_forecasts(catalog:, fulltext:, slugs:, ledger: nil,
                              rewrite_ceiling: Store::Indexer::REWRITE_CEILING)
      slugs.to_h do |slug|
        [slug, Store::Indexer.fts_load_forecast(catalog: catalog, fulltext: fulltext, slug: slug, added_rows: 0,
                                                rewrite_ceiling: rewrite_ceiling, ledger: ledger, diff: false,
                                                quick: true)]
      end
    end

    # One whole_slices line, or nil unless the forecast is the shadow.
    def whole_slice_line(ledger, slug, forecast)
      write = forecast&.write
      return nil unless write&.path == :shadow

      shadow = Store::Indexer::ShadowForecast.new(scope: slug, slugs: [slug], rows: forecast.shadow_rows)
      stage = price_shadow(ledger, shadow)
      why =
        if write.forecast&.flips?
          "the ledger prices the in-place rewrite (~#{format_duration(write.forecast.rewrite)}) above the shadow " \
            "(~#{format_duration(write.forecast.shadow)})"
        else
          "past the #{Eta.commas(Store::Indexer::REWRITE_CEILING)}-row rewrite ceiling"
        end
      "index preflight: #{slug} — the whole-index shadow is LIKELY: this source loads a dictionary lane, so its " \
        "sync rewrites its whole slice (#{Eta.commas(write.written)} rows written, #{Eta.commas(write.deleted)} " \
        "deleted before this sync's own additions), #{why} — the rule the index step applies after the parse; " \
        "the passages_fts shadow over ~#{Eta.commas(forecast.shadow_rows)} rows: " \
        "~#{format_duration(stage.seconds)} (#{stage.basis}). Off a terminal without --allow-whole-index the " \
        "step holds at that decision"
    end

    # == The write unit, priced by its rows
    #
    # MEASURED (2026-12-08): e-rara's `index refresh` printed its slice at
    # 4m06s — the stage's LAST run, over 1,072,513 rows — while the run it
    # fronted wrote 3,446,025 rows and deleted 798,687; the watcher armed
    # its kill at 15 minutes (2.5x the estimate, floored) and killed the
    # writer inside the stage, the slice left pending. A last run is a
    # price only for a run of the same size. The write-path classifier
    # already knows the unit this run takes and its rows (FtsWritePath),
    # and every unit run ledgers the rows it touched (fts_append: rows
    # written; fts_rewrite: written + deleted), so the unit is priced at
    # the ledger's per-row pace times THIS run's rows. The pace is the
    # rated row with the most rows (StageTimings.largest — a small run's
    # fixed tail would be multiplied by millions). No rated row: the unit
    # CANNOT be scaled, the line says so, and the figure is the
    # conservative floor from its rows (the shadow's floor) — never a
    # last run offered as the price.
    UNIT_STAGES = { append: "fts_append", rewrite: "fts_rewrite", fallback: "fts_rewrite" }.freeze

    # The rows a unit's ledger row counts (the refresh's timed_sync_stage
    # rows_of): written for an append; written + deleted for a rewrite.
    def unit_rows(write) = write.path == :append ? write.written : write.written + write.deleted

    # +write+ priced as a Stage under +slug+, or nil when it has no
    # in-place unit (nil, or a :shadow — priced by the shadow stage).
    def price_write(ledger, slug, write)
      stage = write && UNIT_STAGES[write.path] or return nil

      rows = unit_rows(write)
      rated = Store::StageTimings.largest(ledger, kind: "sync", stage: stage)
      if rated.nil?
        return Stage.new(scope: slug, stage: stage, seconds: rows.to_f / SHADOW_FLOOR_ROWS_PER_SECOND,
                         ledgered: false,
                         basis: "UNPRICED — no rated #{stage} row in the ledger, so the rows cannot be scaled; " \
                                "conservative floor at #{Eta.commas(SHADOW_FLOOR_ROWS_PER_SECOND)} rows/s over " \
                                "#{Eta.commas(rows)} rows")
      end

      seconds = rated[:seconds].to_f * rows / rated[:rows]
      Stage.new(scope: slug, stage: stage, seconds: seconds, ledgered: true,
                basis: "ledger: #{format_duration(rated[:seconds])} over #{Eta.commas(rated[:rows])} rows " \
                       "(the biggest rated #{stage} run), scaled for #{Eta.commas(rows)} rows")
    end

    # A LOAD's index step priced before its parse (LongRuns.load_price) from
    # the Indexer::LoadForecast: the write unit by its rows; a :shadow
    # forecast as the whole-index shadow over its rows PLUS the in-place
    # remainder it still writes (the lemma/sidecar rows of every written
    # passage, priced at the append pace — the shadow path's index_slice).
    def price_load_index(ledger, slug:, forecast:)
      write = forecast.write
      return [price_write(ledger, slug, write)].compact unless write.path == :shadow

      shadow = Store::Indexer::ShadowForecast.new(scope: slug, slugs: [slug], rows: forecast.shadow_rows)
      remainder = Store::Indexer::FtsWritePath.new(path: :append, written: write.written, deleted: 0, forecast: nil)
      [price_shadow(ledger, shadow), price_write(ledger, slug, remainder)]
    end

    # The watcher's estimate for a refresh over +scopes+: the ledger's
    # last-run slice stages, except the index_slice of a scope whose unit
    # +priced+ carries (the unit times the slice stage inside it), plus
    # every priced stage. nil when nothing is known.
    def refresh_estimate(ledger, scopes:, priced:)
      scaled = priced.select { |stage| UNIT_STAGES.value?(stage.stage) }.map(&:scope)
      slices = IndexWatcher.ledger_estimate(ledger, kind: "sync", scopes: scopes - scaled,
                                                    stages: IndexWatcher::REFRESH_STAGES).to_f
      unless scaled.empty?
        slices += IndexWatcher.ledger_estimate(ledger, kind: "sync", scopes: scaled,
                                                       stages: IndexWatcher::REFRESH_STAGES - [SLICE_STAGE]).to_f
      end
      total = slices + priced.sum(&:seconds)
      total.positive? ? total : nil
    end

    # The slice stage a priced unit contains (Indexer times index_slice
    # inside the fts_append/fts_rewrite unit).
    SLICE_STAGE = "index_slice"

    # The fallback priced as a Stage (the fallback note): the rebuild's
    # measured corpus index stages summed, or an unledgered zero-second
    # stage when the ledger has none.
    def price_fallback(ledger)
      eta = Eta.for_stages(ledger, kind: "rebuild", scope: "corpus", stages: Rebuild::INDEX_ETA_STAGES)
      if eta.none?
        return Stage.new(scope: "corpus", stage: FALLBACK_STAGE, seconds: 0.0, ledgered: false, basis: eta.render)
      end

      Stage.new(scope: "corpus", stage: FALLBACK_STAGE, seconds: eta.seconds.to_f, ledgered: true,
                basis: "ledger: the last rebuild's corpus index stages (#{Rebuild::INDEX_ETA_STAGES.join(' + ')})")
    end

    def fallback_line(stage)
      price = stage.ledgered ? "~#{format_duration(stage.seconds)} (#{stage.basis})" : stage.basis
      "index preflight: predicted #{FALLBACK_STAGE} (corpus) — the fulltext index is not incremental-ready " \
        "(a table missing or predating its shape), so the refresh falls back to the FULL index rebuild: #{price}"
    end

    # The fallback's refusal (the fallback note): an explicit positive
    # --deadline under the margined cover, or — without --accept-long — a
    # priced total past +budget+. An unledgered fallback proceeds.
    def check_fallback!(stage, accept_long:, deadline_minutes:, budget: BUDGET_SECONDS)
      return nil unless stage.ledgered

      total = stage.seconds
      reason =
        if deadline_minutes.to_f.positive? && deadline_minutes.to_f < cover_minutes(total)
          "--deadline #{format_minutes(deadline_minutes)} cannot cover it (under the #{cover_minutes(total)}-minute " \
            "minimum, #{COVER_MARGIN}x the priced total)"
        elsif !accept_long && total > budget
          "the total is past the #{format_duration(budget)} inline budget"
        end
      return nil if reason.nil?

      raise Refused, "index preflight: this refresh falls back to the FULL index rebuild (the fulltext index is " \
                     "not incremental-ready) — stage #{FALLBACK_STAGE} (corpus), the whole index rebuilt, priced " \
                     "~#{format_duration(total)} (#{stage.basis}); #{reason}, so refusing to start. " \
                     "#{proceed_words(deadline_minutes, total, accept_long: accept_long, budget: budget)} — or " \
                     "schedule it as an owner-fired rebuild"
    end

    # What a refusal suggests (never a --deadline: a typed deadline is a
    # wall-clock kill, the very hazard the watcher's stall kill removed):
    # drop a deadline that cannot cover the run, add --accept-long when the
    # run is past the budget.
    def proceed_words(deadline_minutes, total, accept_long:, budget:)
      fixes = []
      if deadline_minutes.to_f.positive? && deadline_minutes.to_f < cover_minutes(total)
        fixes << "without --deadline (the index watcher then kills only a stalled writer)"
      end
      fixes << "with --accept-long" if !accept_long && total > budget
      "Proceed #{fixes.join(' and ')}"
    end

    # Whether the run is past the inline budget anywhere a refusal for
    # length would fire (check!, check_shadow!, check_fallback!).
    def past_budget?(plans, priced, rebuild, budget: BUDGET_SECONDS)
      return true if plans.any? { |each_plan| each_plan.total && each_plan.total > budget }
      return true if rebuild&.ledgered && rebuild.seconds > budget
      return false if priced.empty?

      plans.sum { |each_plan| each_plan.total || 0 } + priced.sum(&:seconds) > budget
    end

    # One forecast shadow priced as a Stage (class note): the latest
    # fts_shadow row of any scope — scaled by the forecast's rows when the
    # row recorded its own — else the floor from the forecast's size.
    def price_shadow(ledger, forecast)
      last = latest_shadow_row(ledger)
      if last.nil?
        return Stage.new(scope: forecast.scope, stage: SHADOW_STAGE,
                         seconds: forecast.rows.to_f / SHADOW_FLOOR_ROWS_PER_SECOND, ledgered: false,
                         basis: "UNPRICED — no #{SHADOW_STAGE} row in the ledger; conservative floor at " \
                                "#{Eta.commas(SHADOW_FLOOR_ROWS_PER_SECOND)} rows/s")
      end

      scalable = last[:rows]&.positive?
      seconds = scalable ? last[:seconds] * forecast.rows / last[:rows].to_f : last[:seconds].to_f
      basis = "ledger: last run #{format_duration(last[:seconds])}"
      basis += " over #{Eta.commas(last[:rows])} rows; scaled for #{Eta.commas(forecast.rows)}" if scalable
      Stage.new(scope: forecast.scope, stage: SHADOW_STAGE, seconds: seconds, ledgered: true, basis: basis)
    end

    def latest_shadow_row(ledger)
      return nil unless Store::StageTimings.table?(ledger)

      ledger[Store::StageTimings::TABLE].where(kind: "sync", stage: SHADOW_STAGE)
                                        .order(Sequel.desc(:id)).select(:seconds, :rows).first
    end

    def shadow_line(forecast, stage)
      "index preflight: predicted #{describe_shadow(forecast)} — the passages_fts shadow build over " \
        "~#{Eta.commas(forecast.rows)} rows: ~#{format_duration(stage.seconds)} (#{stage.basis})"
    end

    def describe_shadow(forecast)
      members = forecast.scope == "corpus" ? " — #{forecast.slugs.join(' + ')}" : ""
      "#{SHADOW_STAGE} (#{forecast.scope}#{members})"
    end

    # The honest refusal for a forecast shadow (class note). The run
    # refuses when:
    #   - a TYPED positive --deadline is under cover_minutes — the priced
    #     total (slices + shadow) with COVER_MARGIN on top: the operator's
    #     wall-clock kill would land inside the stage and discard the
    #     whole build, --accept-long or not;
    #   - without --accept-long, the priced total passes +budget+.
    # An UNPRICED shadow (no ledger row) is no refusal of its own: the
    # watcher kills only a stalled writer, so a missing price protects
    # nothing — the shadow line says it is unpriced, its conservative
    # floor joins the total, and the ordinary budget rule decides.
    def check_shadow!(plans, shadows, priced, accept_long:, deadline_minutes:, budget: BUDGET_SECONDS)
      return nil if priced.empty?

      total = plans.sum { |each_plan| each_plan.total || 0 } + priced.sum(&:seconds)
      reason =
        if deadline_minutes.to_f.positive? && deadline_minutes.to_f < cover_minutes(total)
          "--deadline #{format_minutes(deadline_minutes)} cannot cover it (under the #{cover_minutes(total)}-minute " \
            "minimum, #{COVER_MARGIN}x the priced total: the kill would land inside the stage)"
        elsif accept_long
          nil
        elsif total > budget
          "the total is past the #{format_duration(budget)} inline budget"
        end
      return nil if reason.nil?

      proceed = proceed_words(deadline_minutes, total, accept_long: accept_long, budget: budget)
      raise Refused, shadow_refusal(shadows, priced, total, reason, proceed: proceed)
    end

    def shadow_refusal(shadows, priced, total, reason, proceed:)
      stages = shadows.zip(priced).map do |forecast, stage|
        price = stage.ledgered ? "priced ~#{format_duration(stage.seconds)} (#{stage.basis})" : stage.basis
        "stage #{describe_shadow(forecast)}, the whole index rewritten append-only over " \
          "~#{Eta.commas(forecast.rows)} rows with the fts governor's consolidation inside it — #{price}"
      end
      "index preflight: this refresh will run the passages_fts shadow build — #{stages.join('; ')}; " \
        "predicted total with the slices ~#{format_duration(total)}, and #{reason}, so refusing to start. " \
        "#{proceed}"
    end

    # The least explicit --deadline (minutes) that covers +total+ seconds.
    def cover_minutes(total) = (total * COVER_MARGIN / 60).ceil

    def format_minutes(minutes)
      value = minutes.to_f
      value == value.floor ? value.to_i.to_s : value.to_s
    end

    # The last-run stages carry their honest basis: a fixed per-run cost
    # read from the last run, not scaled to this one.
    LAST_RUN = "last run, not scaled"

    # The sync's slice stage (until_parsed note): its size is the parse's.
    UNTIL_PARSED = "unknown until parsed — the last run's figure, not a price"

    # +write+ (gate!'s note): the member's forecast write unit — priced by
    # its rows and planned in place of the slice stage it contains. A
    # :shadow write keeps the slice stage (its in-place remainder), labeled.
    def plan(ledger, slug:, stages: IndexWatcher::REFRESH_STAGES, write: nil, until_parsed: false)
      unit = price_write(ledger, slug, write)
      return Plan.new(slug: slug, stages: [unit].compact) unless Store::StageTimings.table?(ledger)

      stages -= [SLICE_STAGE] if unit
      unknown = until_parsed && unit.nil?
      rows = stages.filter_map do |stage|
        last = Store::StageTimings.last(ledger, kind: "sync", scope: slug, stage: stage)
        basis = unknown && stage == SLICE_STAGE ? UNTIL_PARSED : LAST_RUN
        Stage.new(scope: slug, stage: stage, seconds: last[:seconds].to_f, basis: basis) if last
      end
      Plan.new(slug: slug, stages: [unit, *rows].compact, until_parsed: unknown)
    end

    # The printed plan: one header with the predicted total, one line per
    # stage with its basis. Empty when nothing was planned (the non-tty
    # no-estimate rule: "first run — no estimate" on every tiny sync is noise).
    def lines(plan)
      return [] if plan.stages.empty?

      header =
        if plan.until_parsed
          "index preflight: #{plan.slug} — inline index work unknown until parsed (the parse sets the rows the " \
            "index step writes and its write path); the last run's stages, not a price, " \
            "~#{format_duration(plan.total)} in all:"
        else
          "index preflight: #{plan.slug} — predicted inline index work ~#{format_duration(plan.total)} " \
            "(ledger, per stage):"
        end
      [header] +
        plan.stages.map do |row|
          "  #{row.stage} (#{row.scope}): #{format_duration(row.seconds)}#{" — #{row.basis}" if row.basis}"
        end
    end

    # Raise Refused when the plan's total passes +budget+ and the owner
    # did not accept a long run (--accept-long, a heal, or a person at the
    # terminal — gate!'s attended note); nil otherwise.
    def check!(plan, accept_long:, budget: BUDGET_SECONDS)
      return nil if accept_long || plan.total.nil? || plan.total <= budget

      work = if plan.until_parsed
               "last-run inline index work (this run's unknown until parsed)"
             else
               "predicted inline index work"
             end
      raise Refused, "index preflight: #{plan.slug}'s #{work} " \
                     "(~#{format_duration(plan.total)}) exceeds the #{format_duration(budget)} inline budget — " \
                     "refusing to start. Pass --accept-long to run it inline now, or schedule it " \
                     "between phases"
    end
  end
end
