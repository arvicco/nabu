# frozen_string_literal: true

module Nabu
  module Ops
    # The price and the record of `rake builders:same_sentence` — the
    # targeted re-derivation of the same-sentence links and the lemma
    # rollups that read them (Store::LemmaRollup.rebuild!). It ran 27
    # minutes on 2026-12-20 with no estimate printed before it started.
    #
    # Its own wall time lands in the stage ledger (kind/scope of the
    # builder refresh, stage STAGE) so the next run is priced from this
    # one. Before its first own row, the builder refresh's "lemma rollups"
    # stage prices it: that stage runs the very same rebuild! (links
    # first, then the three rollups).
    module SameSentenceRefresh
      KIND = BuilderRefresh::KIND
      SCOPE = BuilderRefresh::SCOPE
      STAGE = "same sentence"
      # The builder refresh's stage that runs the same pass.
      REFRESH_STAGE = "lemma rollups"

      module_function

      # The one line printed before the pass starts.
      def estimate_line(ledger)
        own = Eta.for(ledger, kind: KIND, scope: SCOPE, stage: STAGE)
        return "estimate: #{own.render}" if own.real?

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
      def timed(ledger:, clock: BuilderRefresh::MONOTONIC)
        started = clock.call
        result = yield
        Store::StageTimings.record!(ledger, kind: KIND, scope: SCOPE, stage: STAGE, seconds: clock.call - started) if
          result
        result
      end
    end
  end
end
