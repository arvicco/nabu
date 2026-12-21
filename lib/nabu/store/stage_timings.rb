# frozen_string_literal: true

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
      # caller has no honest denominator.
      def record!(ledger, kind:, scope:, stage:, seconds:, rows: nil, at: Time.now)
        return unless table?(ledger)

        ledger[TABLE].insert(kind: kind, scope: scope, stage: stage,
                             seconds: seconds, rows: rows, finished_at: at)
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
      # fts write-path classifier prices its rewrite-vs-shadow comparison
      # from it (Indexer.fts_path_forecast).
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

      def table?(ledger)
        !ledger.nil? && ledger.table_exists?(TABLE)
      end
    end
  end
end
