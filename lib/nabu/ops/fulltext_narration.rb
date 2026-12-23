# frozen_string_literal: true

require_relative "../eta"
require_relative "../progress_reporter"

module Nabu
  module Ops
    # The full rebuild's fulltext stage, told source by source — a
    # ProgressReporter decorator the CLI wraps around the rebuild's
    # reporter (owner report 2026-12-21: sixty progress lines that named no
    # source and no total, "the output is useless").
    #
    # WHY FROM OUTSIDE THE INDEXER. The passage pass (Store::Indexer
    # #insert_passage_batches) has each row's source in hand but ticks only
    # a running count, and the merge governor labels its reliefs with the
    # engine's segment detail. Both files are under the fulltext index's
    # derivation digest (DerivationFingerprint::INDEX_FILES): any byte
    # changed there makes the next incremental re-derive the whole index.
    # This decorator, in the carved-out ops/ dir, changes only what is
    # PRINTED, never a derived row or a digest.
    #
    # HOW THE COUNT BECOMES A SOURCE. The passage pass streams live
    # passages joined to their documents with no ORDER BY; SQLite's plan
    # for that join scans `documents` in id order and each document's
    # passages through the (document_id, sequence) index (measured on the
    # live catalogue, 2026-12-23: SCAN documents / SEARCH passages USING
    # INDEX passages_document_id_sequence_index). A full rebuild loads
    # each source's documents as one id block (the 2026-12-21 catalogue:
    # 361 sources, 361 runs of source_id in documents id order). So the
    # sources, ordered by their first document id, with their live
    # passage counts (source_stats.live_passages — derived just before the
    # fulltext stage, live-on-live exactly like the pass's own filter),
    # partition the running count: row k belongs to the source whose block
    # holds it. A count past the expected total abandons the positions
    # loudly; an unreadable catalogue says so and counts passages bare.
    #
    # WHAT IT PRINTS. The "fulltext index" stage opens with the total;
    # every source then opens its own stage ("source k of n: slug, N
    # passages (library rows a–b of total)") and its ticks count its own
    # rows; a source passed inside one batch still gets its line, closed
    # on its full count. A governor relief during the pass becomes a stage
    # naming where the pass stands ("merging index segments after passage
    # x of total (in source k of n: slug)"), and the next tick re-opens the
    # source ("— resumed after the merge"), so a relief's own duration is
    # its stage's elapsed. The engine's detail (level, segment count) is
    # kept in brackets under --verbose only. Outside the pass, a lane's
    # relief is named by its lane ("cjk bigram lane — merging index
    # segments"). The pass ends at the next stage of any other name; the
    # last source's label names the silent post-pass that runs inside it.
    # Explanations (on_explain) and notes pass untouched.
    class FulltextNarration
      INDEX_STAGE = "fulltext index"
      PASSAGE_TABLE = "passages_fts"
      GOVERNOR = /\Afts governor: (?<table>\w+) — (?<detail>.+)\z/
      CHUNK = /\Arelief chunk (?<chunk>\d+)\z/
      CONSOLIDATING = /, consolidating\z/
      # The governed tables by the lane a reader knows them as.
      LANES = { "passages_fts" => "fulltext index", "passages_cjk" => "cjk bigram lane",
                "passages_trigram" => "trigram lane" }.freeze
      # What runs inside the passage pass's transaction after its last row
      # and before the next announced stage (Store::Indexer.rebuild!).
      POST_PASS = "then the char postings, the lemma-table indexes and lemma frequencies (no ticks until the " \
                  "next stage)"

      # One block of the passage scan: a source and its live passages.
      Run = Data.define(:slug, :passages)

      # The source blocks in the passage pass's scan order (class note):
      # sources by their first document id, with their live passages;
      # sources holding none are left out (the pass never visits them).
      def self.runs(catalog)
        firsts = catalog[:documents].group(:source_id)
                                    .select(:source_id, Sequel.function(:min, :id).as(:first_id))
        catalog.from(firsts.as(:firsts))
               .join(:source_stats, source_id: Sequel[:firsts][:source_id])
               .join(:sources, id: Sequel[:firsts][:source_id])
               .where(Sequel[:source_stats][:live_passages] >= 1)
               .order(Sequel[:firsts][:first_id])
               .select(Sequel[:sources][:slug], Sequel[:source_stats][:live_passages])
               .map { |row| Run.new(slug: row[:slug], passages: row[:live_passages]) }
      end

      # +progress+ wrapped: stages and ticks narrated, everything else as is.
      # +runs+ is called once, when the fulltext stage opens (the source
      # statistics are fresh by then).
      def self.wrap(progress, runs:, verbose: false)
        narration = new(progress, runs: runs, verbose: verbose)
        progress.with(on_stage: narration.method(:stage), on_load_tick: narration.method(:load_tick))
      end

      def initialize(progress, runs:, verbose: false)
        @down = progress
        @runs_source = runs
        @verbose = verbose
        @pass = false
      end

      def stage(label, eta = nil)
        if label == INDEX_STAGE
          open_pass(eta)
        elsif (governor = GOVERNOR.match(label))
          relief(governor, eta)
        else
          @pass = false
          emit_stage(label, eta)
        end
      end

      def load_tick(processed, errored)
        return emit_tick(processed, errored) unless @pass && @runs

        @processed = processed
        return abandon(processed, errored) if processed > @total

        index = run_at(processed)
        advance_to(index, errored) if index != @current || @resume
        emit_tick(processed - @starts[index], errored)
      end

      private

      def open_pass(eta)
        @pass = true
        @current = nil
        @resume = false
        @processed = 0
        @runs, problem = read_runs
        if @runs
          @starts = @runs.each_with_object([0]) { |run, starts| starts << (starts.last + run.passages) }
          @total = @starts.pop
          sources = "#{commas(@runs.size)} source#{'s' unless @runs.size == 1}"
          emit_stage("#{INDEX_STAGE} — #{commas(@total)} passages from #{sources}, source by source", eta)
        else
          emit_stage("#{INDEX_STAGE} — source positions unreadable (#{problem}); counting passages", eta)
        end
      end

      def read_runs
        runs = @runs_source.call
        runs.empty? ? [nil, "no live passages in the source statistics"] : [runs, nil]
      rescue Sequel::Error => e
        [nil, e.message.lines.first.to_s.strip]
      end

      # The run holding row +processed+ (1-based: the last row written).
      def run_at(processed)
        target = [processed - 1, 0].max
        (@starts.bsearch_index { |start| start > target } || @starts.size) - 1
      end

      # Close the current source on its full count, give every source the
      # batch passed over its own line, then open +index+.
      def advance_to(index, errored)
        from = @current || -1
        if index > from
          # A merge stage is open: the source it interrupted re-opens to
          # close on its full count, never the merge's line.
          emit_stage(source_label(@current, resumed: true), nil) if @current && @resume
          emit_tick(@runs[@current].passages, errored) if @current
          ((from + 1)...index).each do |passed|
            emit_stage(source_label(passed), nil)
            emit_tick(@runs[passed].passages, errored)
          end
        end
        emit_stage(source_label(index, resumed: @resume && index == @current), nil)
        @current = index
        @resume = false
      end

      def abandon(processed, errored)
        emit_stage("#{INDEX_STAGE} — passages past the #{commas(@total)} the source statistics hold; source " \
                   "positions abandoned, counting passages", nil)
        @runs = nil
        emit_tick(processed, errored)
      end

      def relief(governor, eta)
        table = governor[:table]
        detail = governor[:detail]
        chunk = CHUNK.match(detail)
        if @pass && table == PASSAGE_TABLE && @runs
          @resume = true
          emit_stage("#{INDEX_STAGE} — merging index segments#{", chunk #{chunk[:chunk]}" if chunk} after passage " \
                     "#{commas(@processed)} of #{commas(@total)}#{where_now}#{bracket(detail, chunk)}", eta)
        else
          @pass = false unless table == PASSAGE_TABLE
          lane = LANES.fetch(table, table)
          emit_stage("#{lane} — merging index segments#{", chunk #{chunk[:chunk]}" if chunk}" \
                     "#{bracket(detail, chunk)}", eta)
        end
      end

      def where_now
        return "" if @current.nil?

        " (in source #{@current + 1} of #{@runs.size}: #{@runs[@current].slug})"
      end

      # The engine's own detail, under --verbose only.
      def bracket(detail, chunk)
        return "" unless @verbose && chunk.nil?

        " [#{detail.sub(CONSOLIDATING, '')}]"
      end

      def source_label(index, resumed: false)
        run = @runs[index]
        first = @starts[index] + 1
        last = @starts[index] + run.passages
        label = "#{INDEX_STAGE} — source #{index + 1} of #{@runs.size}: #{run.slug}, #{commas(run.passages)} " \
                "passages (library rows #{commas(first)}–#{commas(last)} of #{commas(@total)})"
        label += "; #{POST_PASS}" if index == @runs.size - 1
        label += " — resumed after the merge" if resumed
        label
      end

      def emit_stage(label, eta) = @down.on_stage&.call(label, eta)

      def emit_tick(processed, errored) = @down.on_load_tick&.call(processed, errored)

      def commas(count) = Eta.commas(count)
    end
  end
end
