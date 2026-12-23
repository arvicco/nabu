# frozen_string_literal: true

# Nabu::Store::Indexer — the merge governor.
# A partial of lib/nabu/store/indexer.rb, which loads it.
module Nabu
  module Store
    module Indexer
      module_function

      # -- the merge governor (the 2026-11-11 crisis-merge stall) ------------

      # The governor for +table+'s batch loop, or nil when the table is not
      # governed (governed_fts_tables: the contentless shape only — a
      # legacy contentful file keeps the old untouched path, like every
      # other recipe of this family).
      def fts_governor(fulltext, table, progress: nil, ledger: nil)
        return nil unless governed_fts_tables(fulltext).include?(table)

        FtsGovernor.new(fulltext: fulltext, table: table, progress: progress, ledger: ledger)
      end

      # The governed tables by the lane a reader knows them as.
      GOVERNED_LANES = { TABLE => "fulltext index", CJK_TABLE => "cjk bigram lane",
                         TRIGRAM_TABLE => "trigram lane" }.freeze

      # A relief's progress line: the lane being merged, the chunk when the
      # relief is long, and the engine's +detail+ (the over-limit level or
      # the total) in brackets — passed only on a --verbose run. An
      # unknown table is named as itself.
      def governor_label(table, chunk: nil, detail: nil)
        label = "#{GOVERNED_LANES.fetch(table.to_sym, table)} — merging index segments"
        label += ", chunk #{chunk}" if chunk
        label += " [#{detail}]" if detail
        label
      end

      # The governor's decision over a decoded FtsStructure::Structure:
      # { level:, segments: } for the FIRST level past +level_limit+,
      # else { total: } when the total passes +total_limit+, else nil.
      # AT a limit is fine — only past it fires. A nil structure (no
      # record yet) is no pressure.
      def governor_pressure(structure, level_limit:, total_limit:)
        return nil if structure.nil?

        structure.levels.each_with_index do |level, index|
          count = level[:segments].size
          return { level: index, segments: count } if count > level_limit
        end
        return { total: structure.total_segments } if structure.total_segments > total_limit

        nil
      end

      # Holds the crisis-distance invariant over one governed batch loop
      # (class note: the governor). The loop calls #tick! after every
      # batch; every +cadence+ ticks the live structure is read, and
      # pressure is relieved in bounded merge chunks right there, between
      # batches — never inside one. Limits are parameters (the constants
      # are the defaults) so the decision is testable at small scale.
      # Inside a wrapping transaction (rebuild!'s streaming pass, the small
      # slice's atomic swap) the chunks still run — they keep the structure
      # bounded either way — but the checkpoint is skipped: a checkpoint
      # cannot reclaim an open transaction's frames.
      #
      # +ledger+ (optional): each relief is RECORDED as the sync stage
      # "fts_relief" (scope: the table) with rows = the pressure's page
      # count — the over-limit level's pages, or the whole structure's on
      # the total line — taken from the very structure record the pressure
      # decision read before relief started (no extra read: the fts5
      # structure record is O(1)). StageTimings then holds a real
      # seconds-per-page rate, so a big append's relief debt is priced from
      # the ledger instead of discovered mid-run. Recording only: the
      # relief itself — its chunks, stall detection, ticks and
      # checkpoints — is exactly the ledger-less one.
      class FtsGovernor
        RELIEF_STAGE = "fts_relief"

        attr_reader :table, :batches, :checks, :relief_chunks, :ledger

        def initialize(fulltext:, table:, progress: nil, cadence: GOVERNOR_CHECK_EVERY_BATCHES,
                       level_limit: GOVERNOR_LEVEL_LIMIT, total_limit: FtsStructure::SEGMENT_WARN, ledger: nil)
          @fulltext = fulltext
          @table = table
          @progress = progress
          @ledger = ledger
          @cadence = cadence
          @level_limit = level_limit
          @total_limit = total_limit
          @batches = 0
          @checks = 0
          @relief_chunks = 0
        end

        def tick!
          @batches += 1
          check! if (@batches % @cadence).zero?
        end

        # Read the structure; relieve any pressure. Returns the chunks run.
        def check!
          @checks += 1
          found = pressure
          found ? relieve!(found) : 0
        end

        # Bounded chunks until both limits hold again or the engine reports
        # a no-op (nothing left it will merge at this grain), then a WAL
        # checkpoint when no transaction holds the frames. The loop TICKS
        # and checkpoints every 25 chunks (the consolidate_merges! cadence):
        # the first relief against a debt-laden standing index can run
        # thousands of chunks, and a long silent relief would be the very
        # single-announcement opacity the governor exists to end.
        def relieve!(found)
          pages = pressure_pages(found)
          label = Indexer.governor_label(@table, detail: (describe(found) if verbose?))
          return relief_loop(label) unless ledger

          Indexer.timed_sync_stage(ledger, @table.to_s, "fts_relief", label, @progress,
                                   rows_of: ->(_) { pages },
                                   eta: Nabu::Eta.for(ledger, kind: "sync", scope: @table.to_s,
                                                              stage: RELIEF_STAGE, rows: pages)) do
            relief_loop(nil)
          end
        end

        private

        # The relief proper. +label+ is announced here when no recorder
        # announced it (the ledger-less governor).
        def relief_loop(label)
          @progress&.stage(label) if label
          chunks = 0
          loop do
            chunks += 1
            if (chunks % 25).zero?
              @progress&.stage(Indexer.governor_label(@table, chunk: chunks))
              Indexer.checkpoint_wal!(@fulltext, progress: @progress) unless @fulltext.in_transaction?
            end
            break if Indexer.merge_chunk!(@fulltext, @table) < MERGE_NOOP_LINE
            break if pressure.nil?
          end
          @relief_chunks += chunks
          Indexer.checkpoint_wal!(@fulltext, progress: @progress) unless @fulltext.in_transaction?
          chunks
        end

        # The structure the latest pressure decision read is kept, so the
        # recorder's page count costs no second read.
        def pressure
          @structure = FtsStructure.read(@fulltext, @table)
          Indexer.governor_pressure(@structure, level_limit: @level_limit, total_limit: @total_limit)
        end

        # A --verbose run: its reporter carries the stage guide's explainer
        # (ProgressReporter#on_explain is nil on every other run). A
        # duck-typed reporter without it is a plain run.
        def verbose?
          @progress.respond_to?(:on_explain) && !@progress.on_explain.nil?
        end

        def pressure_pages(found)
          return @structure.pages unless found.key?(:level)

          @structure.levels[found[:level]][:segments].sum { |seg| seg[:pgno_last] - seg[:pgno_first] + 1 }
        end

        def describe(found)
          return "level #{found[:level]} at #{found[:segments]} segments" if found.key?(:level)

          "#{found[:total]} segments total (line #{@total_limit})"
        end
      end
    end
  end
end
