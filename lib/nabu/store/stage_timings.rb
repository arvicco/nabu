# frozen_string_literal: true

require_relative "../duration_format"

module Nabu
  module Store
    # The durable per-stage wall-time record (P78-r1: every long pass
    # should say how long it expects to run). The P36-0 profiler measured
    # per-source/per-stage rebuild times all along and DISCARDED them
    # ("observability only"); this module keeps the latest facts in the
    # history LEDGER (migration 009 — the owner-ruled home: operational history,
    # not f(canonical), and a rebuild must never wipe the very timings that
    # predict it) so the next run can say "~6m (last run 5m48s over N rows)".
    #
    # Keyed (kind, scope, stage): kind names the operation family
    # ("rebuild", "sync", "drill", "builders"), scope the source slug or "corpus",
    # stage the profiler's stage name. Append-only history — the LATEST row
    # governs the estimate — and +rows+ carries the run's work size so the
    # ETA renderer (P78-r2) can scale by row-count drift instead of
    # silently aging (the era-bound-constants rule).
    #
    # Reader convention (QuarantineBaseline's): a nil ledger (fresh
    # machine) or a pre-009 ledger (read paths never migrate) reads as "no
    # history — first run, no estimate", and record! silently declines
    # rather than crashing (write paths migrate first, so in practice the
    # table is there).
    module StageTimings
      TABLE = :stage_timings

      module_function

      # Append one stage's wall time. +rows+ is the run's work size for
      # that stage (documents replayed, passages indexed…), nil when the
      # caller has no honest denominator. +forecast+ (seconds) is the
      # price the stage printed before it ran, when it printed one: it is
      # ledgered beside the measurement (the forecast check below).
      # +written+ (a load stage: the documents it wrote — added + updated —
      # beside +rows+, the documents it read; ledger migration 019) is what
      # Ops::LoadCost fits a load's price over. Returns the measurement's
      # row id.
      def record!(ledger, kind:, scope:, stage:, seconds:, rows: nil, at: Time.now, forecast: nil, written: nil)
        return unless table?(ledger)

        fields = { kind: kind, scope: scope, stage: stage, seconds: seconds, rows: rows, finished_at: at }
        fields[:written] = written unless written.nil?
        id = ledger[TABLE].insert(fields)
        if forecast
          ledger[TABLE].insert(kind: FORECAST_KIND, scope: scope, stage: stage,
                               seconds: forecast, rows: rows, finished_at: at)
        end
        id
      end

      # Stamp the work-size denominator onto rows already flushed (a run
      # that flushes each stage as it ends learns its corpus denominator —
      # the indexed passage count — only later). +ids+ are record!'s
      # return values; nils (a table-less ledger) are skipped.
      def denominate!(ledger, ids, rows:)
        ids = Array(ids).compact
        return if ids.empty? || !table?(ledger)

        ledger[TABLE].where(id: ids).update(rows: rows)
      end

      # The governing (latest) row for one (kind, scope, stage) —
      # {seconds:, rows:, finished_at:} — or nil ("first run, no estimate").
      def last(ledger, kind:, scope:, stage:)
        return nil unless table?(ledger)

        ledger[TABLE].where(kind: kind, scope: scope, stage: stage)
                     .order(Sequel.desc(:id))
                     .select(:seconds, :rows, :finished_at)
                     .first
      end

      # The latest +stage+ row under +kind+ of ANY scope — {seconds:, rows:,
      # finished_at:} or nil. The price of a corpus-wide pass recorded under
      # whichever source's run paid it (the post-load planner-statistics
      # pass: its cost is the library's size, not the source's).
      def latest_any_scope(ledger, kind:, stage:)
        return nil unless table?(ledger)

        ledger[TABLE].where(kind: kind, stage: stage).order(Sequel.desc(:id))
                     .select(:seconds, :rows, :finished_at).first
      end

      # The governing row of EVERY (scope, stage) recorded under +kind+ —
      # [{scope:, stage:, seconds:, rows:, finished_at:}] — the whole-run
      # view a summed estimate reads (the reconstruction plan's rebuild
      # line). Empty without history.
      def latest_per_stage(ledger, kind:)
        return [] unless table?(ledger)

        latest = ledger[TABLE].where(kind: kind).group(:scope, :stage).select { max(id) }
        ledger[TABLE].where(id: latest).order(:scope, :stage)
                     .select(:scope, :stage, :seconds, :rows, :finished_at).all
      end

      # Seconds per row of the latest +stage+ row of ANY scope that
      # recorded a positive row count (the cost of a corpus-shaped stage is
      # its size, not whose run paid it) — nil without such a row. The
      # fts write-path classifier prices its SHADOW side from it — a
      # stage that always runs at corpus size, so its ratio is its pace
      # (Indexer.fts_path_forecast). Never price a small unit by it: its
      # fixed tail would be multiplied by the rows (unit_price instead).
      def rate(ledger, kind:, stage:)
        return nil unless table?(ledger)

        row = ledger[TABLE].where(kind: kind, stage: stage).where(Sequel[:rows] >= 1)
                           .order(Sequel.desc(:id)).select(:seconds, :rows).first
        row && (row[:seconds].to_f / row[:rows])
      end

      # The rated +stage+ row of ANY scope that recorded the MOST rows —
      # {seconds:, rows:} or nil. The price of a big write reads it rather
      # than the latest row: an fts write unit carries a fixed tail (the
      # eager consolidation, the merge probe — ~20 s on the live box), so a
      # small run's seconds-per-row, scaled to millions of rows, prices the
      # tail millions of times over; the biggest run amortizes it best.
      def largest(ledger, kind:, stage:)
        return nil unless table?(ledger)

        ledger[TABLE].where(kind: kind, stage: stage).where(Sequel[:rows] >= 1)
                     .order(Sequel.desc(:rows), Sequel.desc(:id)).select(:seconds, :rows).first
      end

      # == The fitted unit price: a fixed part plus a per-row part
      #
      # MEASURED 2026-12-26: a sync of one source held its index step
      # because the in-place rewrite of 7,697 rows was forecast at ~919
      # minutes against ~100 for the whole-index shadow. The forecast was
      # rate × rows, the rate the LATEST rated fts_rewrite run's
      # seconds / rows — a 4-row run of 28.7 s, i.e. 7.16 s a row. Every
      # in-place write pays a fixed tail (~27 s on the live box: the eager
      # consolidation, the merge probe, the census), so a small run's
      # ratio prices that tail once per row. The same slice was rewritten
      # the same day in 99 s. So a unit is priced by the least-squares
      # line seconds = fixed + per_row × rows over EVERY rated run of the
      # stage (any scope: the cost is the write's size), clamped so
      # neither part goes negative. +worst_miss+ is the fit's own largest
      # ratio between fitted and measured seconds over its runs (≥ 1).
      Fit = Data.define(:fixed, :per_row, :runs, :max_rows, :worst_miss) do
        def seconds(rows) = fixed + (per_row * rows)
      end

      # The Fit over +stage+'s rated rows under +kind+, or nil with fewer
      # than two distinct row counts (no line through one point).
      def fit(ledger, kind:, stage:)
        points = rated_points(ledger, kind: kind, stage: stage)
        return nil if points.map(&:first).uniq.size < 2

        fixed, per_row = least_squares(points)
        Fit.new(fixed: fixed, per_row: per_row, runs: points.size, max_rows: points.map(&:first).max,
                worst_miss: worst_miss(points) { |rows| fixed + (per_row * rows) })
      end

      # [[rows, seconds]] of every rated run (rows ≥ 1).
      def rated_points(ledger, kind:, stage:)
        return [] unless table?(ledger)

        ledger[TABLE].where(kind: kind, stage: stage).where(Sequel[:rows] >= 1)
                     .select_map(%i[rows seconds]).map { |rows, seconds| [rows.to_f, seconds.to_f] }
      end

      # Ordinary least squares, clamped: a falling line is no line (the
      # mean, flat); a negative fixed part refits through the origin.
      def least_squares(points)
        n = points.size.to_f
        mean_x = points.sum(&:first) / n
        mean_y = points.sum(&:last) / n
        spread = points.sum { |x, _| (x - mean_x)**2 }
        per_row = points.sum { |x, y| (x - mean_x) * (y - mean_y) } / spread
        return [mean_y, 0.0] unless per_row.positive?

        fixed = mean_y - (per_row * mean_x)
        return [fixed, per_row] unless fixed.negative?

        [0.0, points.sum { |x, y| x * y } / points.sum { |x, _| x * x }]
      end

      def worst_miss(points)
        points.map do |rows, seconds|
          fitted = yield(rows)
          next Float::INFINITY unless fitted.positive? && seconds.positive?

          [fitted / seconds, seconds / fitted].max
        end.max
      end

      # A unit's price: +seconds+ and the one-clause +basis+.
      Price = Data.define(:seconds, :basis)

      # The price of a +stage+ unit of +rows+ rows (the write-path
      # classifier's rewrite side, the preflight's write units): the Fit
      # inside the measured range; past the biggest measured run, never
      # less than that run's own pace scaled (largest) — no extrapolation
      # passed off as measurement. One rated row count: its biggest run's
      # pace scaled. nil without a rated run.
      def unit_price(ledger, kind:, stage:, rows:)
        biggest = largest(ledger, kind: kind, stage: stage) or return nil

        scaled = biggest[:seconds].to_f * rows / biggest[:rows]
        pace = "#{format_seconds(biggest[:seconds])} over #{commas(biggest[:rows])} rows"
        line = fit(ledger, kind: kind, stage: stage)
        return Price.new(seconds: scaled, basis: "one rated #{stage} run (#{pace})") if line.nil?

        basis = "fit over #{line.runs} #{stage} runs: #{format_seconds(line.fixed)} + " \
                "#{format('%.3f', line.per_row * 1000)} ms/row, worst miss #{format('%.1f', line.worst_miss)}x"
        inside = rows <= line.max_rows || line.seconds(rows) >= scaled
        return Price.new(seconds: line.seconds(rows), basis: basis) if inside

        Price.new(seconds: scaled, basis: "#{basis}; past the biggest measured run (#{pace}), that pace scaled")
      end

      # == Forecast against measurement
      #
      # A stage that printed a forecast ledgers it (record!'s +forecast+)
      # as a FORECAST_KIND row with the measurement's scope, stage, rows
      # and finished_at — the pair's key. No reader of the measured kinds
      # sees it. `nabu index doctor` reads the pairs and flags every
      # forecast that missed by more than MISS_FACTOR either way.
      FORECAST_KIND = "forecast"
      MISS_FACTOR = 5.0
      # const: the misses the doctor names, newest first (the rest counted)
      MISS_LINES = 10

      Check = Data.define(:scope, :stage, :rows, :forecast, :measured, :at) do
        def ratio = forecast.positive? && measured.positive? ? [forecast / measured, measured / forecast].max : nil
        def direction = forecast > measured ? "over" : "under"
        def missed?(factor = MISS_FACTOR) = ratio.nil? || ratio > factor
      end

      # Every forecast paired with its measurement, oldest first.
      def forecast_checks(ledger)
        return [] unless table?(ledger)

        ledger[TABLE].where(kind: FORECAST_KIND).order(:id).all.filter_map do |row|
          measured = ledger[TABLE].exclude(kind: FORECAST_KIND)
                                  .where(scope: row[:scope], stage: row[:stage], finished_at: row[:finished_at])
                                  .order(Sequel.desc(:id)).get(:seconds)
          next unless measured

          Check.new(scope: row[:scope], stage: row[:stage], rows: row[:rows], forecast: row[:seconds].to_f,
                    measured: measured.to_f, at: row[:finished_at])
        end
      end

      def forecast_misses(ledger, factor: MISS_FACTOR)
        forecast_checks(ledger).select do |check|
          check.missed?(factor)
        end
      end

      # The doctor's lines: a count, and one ⚠ line per miss — the
      # newest MISS_LINES, newest first, the older ones counted. Empty
      # without a ledger.
      def forecast_lines(ledger, factor: MISS_FACTOR)
        return [] unless table?(ledger)

        checks = forecast_checks(ledger)
        if checks.empty?
          return ["index forecasts: none recorded yet (each index write records its printed forecast beside " \
                  "its measured time)"]
        end

        limit = "#{format('%g', factor)}x"
        misses = checks.select { |check| check.missed?(factor) }
        if misses.empty?
          return ["index forecasts: #{checks.size} recorded, every one within #{limit} of its measured time"]
        end

        shown = misses.last(MISS_LINES).reverse
        newest = misses.size > shown.size ? " (the newest #{shown.size})" : ""
        lines = ["index forecasts: #{checks.size} recorded, #{misses.size} missed by more than #{limit}#{newest}:"]
        lines.concat(shown.map { |check| miss_line(check) })
        older = misses.size - shown.size
        lines << "  … and #{older} older miss#{'es' unless older == 1}" if older.positive?
        lines
      end

      def miss_line(check)
        ratio = check.ratio ? "#{check.ratio.round}x #{check.direction}" : "no ratio"
        "  ⚠ #{check.scope} #{check.stage} (#{commas(check.rows || 0)} rows) #{check.at.to_s[0, 10]}: " \
          "forecast #{format_seconds(check.forecast)}, measured #{format_seconds(check.measured)} — #{ratio}"
      end

      def format_seconds(seconds) = VOICE.format_duration(seconds.to_f)
      VOICE = Object.new.extend(DurationFormat)

      def commas(count) = count.to_i.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

      def table?(ledger)
        !ledger.nil? && ledger.table_exists?(TABLE)
      end
    end
  end
end
