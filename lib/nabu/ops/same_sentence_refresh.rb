# frozen_string_literal: true

module Nabu
  module Ops
    # The price and the record of `rake builders:same_sentence` — the
    # targeted re-derivation of the same-sentence links and the lemma
    # rollups that read them (Store::LemmaRollup.rebuild!). It ran 27
    # minutes on 2026-12-20 with no estimate printed before it started.
    #
    # Its own wall time lands in the stage ledger (kind/scope of the
    # builder refresh, stage STAGE) with its INPUT SIZE — the lemma index
    # rows (Store::LemmaRollup.input_rows) — so the next run is priced from
    # this one scaled to the index it will read. On 2027-01-02 a run priced
    # at its last run (16m54s, no size on record) met an index grown by the
    # machine-made Latin, Syriac and Tibetan lemmas and was stopped after
    # 54 minutes in its rollup: a last run that recorded no size does not
    # price a grown index — the declared pace over today's rows does.
    # Before any own row, the builder refresh's "lemma rollups" stage
    # prices it (that stage runs the very same rebuild!: links first, then
    # the three rollups); with neither, the pace.
    module SameSentenceRefresh
      KIND = BuilderRefresh::KIND
      SCOPE = BuilderRefresh::SCOPE
      STAGE = "same sentence"
      # The builder refresh's stage that runs the same pass.
      REFRESH_STAGE = "lemma rollups"
      # const: seconds a lemma index row for the whole pass — MEASURED 2027-01-02 on the live library, read-only: a
      # rollup piece reads 2.5 µs a row cold (2.55M corpus-corporum rows in 6.3 s), 1.9 warm (perseus-latin); the
      # lemma-less sources' walk (~124M passages, ~1.5 min), the swap (~40 s for 7M rows), the links, the mix and
      # the curve make up the rest. 198M rows → ~16.5 min. Used only until a run records its own size.
      SECONDS_PER_ROW = 5e-6

      module_function

      # The one line printed before the pass starts. +rows+: the lemma
      # index rows it will read (nil: unknown).
      def estimate_line(ledger, rows: nil)
        own = Eta.for(ledger, kind: KIND, scope: SCOPE, stage: STAGE, rows: rows)
        return "estimate: #{own.render}" if own.real? && (own.scaled_rows || rows.nil?)

        if rows
          basis = own.real? ? "the last run, #{Eta.format_seconds(own.basis_seconds)}, recorded no input size" : nil
          return paced_line(rows, basis || "no run on record")
        end

        refresh = Eta.for(ledger, kind: KIND, scope: SCOPE, stage: REFRESH_STAGE)
        if refresh.real?
          return "estimate: ~#{Eta.format_seconds(refresh.seconds)} (no run of its own on record; the builder " \
                 "refresh's #{REFRESH_STAGE} stage, the same pass, last took " \
                 "#{Eta.format_seconds(refresh.basis_seconds)})"
        end

        "estimate: #{Eta::NONE.render}"
      end

      # Run the block timed; a non-nil result records the wall time (a nil
      # result — no rollups to re-derive — records nothing, so a no-op never
      # prices the next run). Returns the block's value.
      def timed(ledger:, clock: BuilderRefresh::MONOTONIC, rows: nil)
        started = clock.call
        result = yield
        if result
          Store::StageTimings.record!(ledger, kind: KIND, scope: SCOPE, stage: STAGE, seconds: clock.call - started,
                                              rows: rows)
        end
        result
      end

      def paced_line(rows, basis)
        "estimate: ~#{Eta.format_seconds(rows * SECONDS_PER_ROW)} (#{Eta.commas(rows)} lemma index rows × the " \
          "declared pace of #{format('%g', SECONDS_PER_ROW * 1e6)} µs a row; #{basis})"
      end
    end
  end
end
