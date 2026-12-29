# frozen_string_literal: true

require_relative "../eta"
require_relative "../store/stage_timings"

module Nabu
  module Ops
    # What one source's load costs, fitted from its own recorded loads
    # (ledger migration 019). A load reads every document it holds and
    # writes only the added and revised ones, and the two cost differently:
    # an unchanged document is a compare, a written one its passages and
    # their index rows. Scaling the last load by the documents HELD prices
    # a load that writes many as one that writes few (the Oracc loads of
    # 2026-12: 17,727 documents written in 166 s and 38,193 in 323 s, about
    # 140,000 read each time).
    #
    # The fit: seconds = per_read × documents read + per_written × documents
    # written, least squares over the source's latest sync load rows that
    # record both counts (FIT_ROWS at most, at least two whose mix of the
    # two counts differs). A coefficient the data drives below zero is
    # dropped and the other refitted alone; nothing fitted (too few rows,
    # one mix only) is nil and the caller keeps its own rule.
    #
    # Under ops/, outside the derivation fingerprint: it reads the ledger
    # and writes nothing.
    module LoadCost
      # const: the latest load rows a fit reads
      FIT_ROWS = 8

      # One fitted load cost: seconds per document read and per document
      # written, and the number of recorded loads it rests on.
      Fit = Data.define(:per_read, :per_written, :loads) do
        def seconds(read:, written:) = (per_read * read) + (per_written * written)

        def describe
          "fitted over the last #{loads} loads: #{ms(per_read)} a document read + #{ms(per_written)} a " \
            "document written"
        end

        def ms(rate) = format("%.2f ms", rate * 1000.0)
      end

      module_function

      # The fit for +slug+'s sync loads, or nil.
      def fit(ledger, slug:)
        return nil unless ledger && Store::StageTimings.table?(ledger)

        table = ledger[Store::StageTimings::TABLE]
        return nil unless table.columns.include?(:written)

        rows = table.where(kind: "sync", scope: slug, stage: "load").exclude(written: nil)
                    .where(Sequel[:rows] >= 1).order(Sequel.desc(:id)).limit(FIT_ROWS)
                    .select_map(%i[rows written seconds])
        solve(rows)
      end

      # Least squares for seconds = a·read + b·written over [read, written,
      # seconds] triples (no intercept); nil when the triples cannot fix
      # both rates or one alone.
      def solve(rows)
        return nil if rows.size < 2

        xx = rows.sum { |r, _, _| r.to_f * r }
        xy = rows.sum { |r, w, _| r.to_f * w }
        yy = rows.sum { |_, w, _| w.to_f * w }
        xt = rows.sum { |r, _, t| r.to_f * t }
        yt = rows.sum { |_, w, t| w.to_f * t }
        det = (xx * yy) - (xy * xy)
        return nil if det.abs <= 1e-9 * xx * yy

        a = ((xt * yy) - (yt * xy)) / det
        b = ((yt * xx) - (xt * xy)) / det
        if b.negative?
          a = xt / xx
          b = 0.0
        end
        if a.negative?
          a = 0.0
          b = yy.positive? ? yt / yy : 0.0
        end
        return nil unless a >= 0 && b >= 0 && (a + b).positive?

        Fit.new(per_read: a, per_written: b, loads: rows.size)
      end
    end
  end
end
