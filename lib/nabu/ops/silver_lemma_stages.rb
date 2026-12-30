# frozen_string_literal: true

require "json"
require_relative "../lemma_shelf"
require_relative "../store/stage_timings"
require_relative "../store/rebuild_runs"
require_relative "../store/derivation_stamp"

module Nabu
  module Ops
    # The silver-lemma projection as stages of `nabu rebuild` (owner ruling
    # 2026-12-30: a rebuild takes care of everything — no command to
    # remember after it). The machine-made lemmas live on the local-lemmas
    # shelf (Nabu::LemmaShelf); a full rebuild drops the index and the
    # indexer only announces the shelf. The rebuild command then projects
    # every language lane the shelf holds, one stage each, through the very
    # pass `lemma-enrich LANG --index-only` runs (CLI#lemma_index_only).
    #
    # This module holds the bookkeeping around that pass, none of the pass:
    #
    # - the stage names. A rebuild stage is recorded in the ledger's
    #   stage_timings as kind "rebuild" (the full run) or "incremental",
    #   scope "corpus", stage "silver_lemmas_<lang>" — the rows the next
    #   preflight prices it from. A standalone `lemma-enrich LANG
    #   --index-only` records kind "lemma", scope LANG, stage
    #   "index_only" — the run card's price for that command, and the
    #   preflight's labelled first estimate for a language no rebuild
    #   has projected yet;
    # - the languages a shelf holds (none when it is absent or empty);
    # - for the incremental flavour, which lanes the run left without
    #   their rows (#owed);
    # - the run row: the stages added to its planned set, and a failed
    #   projection reopening a row the rebuild had already closed.
    #
    # Lives in ops/ (outside every derivation digest): it derives no row.
    module SilverLemmaStages
      PREFIX = "silver_lemmas_"
      STANDALONE_KIND = "lemma"
      STANDALONE_STAGE = "index_only"
      TIER = "silver"

      # Why an incremental run re-projects a lane (#owed).
      Owed = Data.define(:language, :reason)

      module_function

      def stage(language) = "#{PREFIX}#{language}"

      def label(language) = "silver lemmas #{language}"

      # The language a stage name carries, or nil.
      def language_of(stage)
        name = stage.to_s
        name.start_with?(PREFIX) ? name.delete_prefix(PREFIX) : nil
      end

      # The shelf when it exists, else nil.
      def shelf(config)
        dir = LemmaShelf.dir(config)
        Dir.exist?(dir) ? LemmaShelf.new(dir: dir) : nil
      end

      # The language lanes the shelf holds, sorted ([] for no shelf or an
      # empty one).
      def languages(config)
        shelf(config)&.languages || []
      end

      # The one line a rebuild prints for an absent or empty shelf.
      def nothing_line(config)
        "silver lemmas: no local-lemmas shelf with any lane at #{LemmaShelf.dir(config)} — nothing to project"
      end

      # The line the rebuild prints right after the indexer's announcement
      # of the shelf.
      def next_line(languages)
        "silver lemmas: this rebuild projects the shelf itself once the index and the lemma rollups " \
          "are built — #{languages.join(', ')}"
      end

      # Record one projection's wall time.
      def record!(ledger, kind:, language:, seconds:, rows:)
        Store::StageTimings.record!(ledger, kind: kind, scope: "corpus", stage: stage(language),
                                            seconds: seconds, rows: rows)
      end

      def record_standalone!(ledger, language:, seconds:, rows:)
        Store::StageTimings.record!(ledger, kind: STANDALONE_KIND, scope: language, stage: STANDALONE_STAGE,
                                            seconds: seconds, rows: rows)
      end

      # The latest standalone projection row of +language+, or nil.
      def standalone_row(ledger, language)
        Store::StageTimings.last(ledger, kind: STANDALONE_KIND, scope: language, stage: STANDALONE_STAGE)
      end

      # This process's rebuild run row (the latest row it opened), or nil.
      def run_row(ledger)
        return nil unless Store::RebuildRuns.table?(ledger)

        ledger[Store::RebuildRuns::TABLE].where(pid: Process.pid).order(Sequel.desc(:id)).first
      end

      # The projection stages join the run row's planned set.
      def plan!(ledger, languages)
        row = run_row(ledger)
        return if row.nil? || languages.empty?

        planned = JSON.parse(row[:planned_stages].to_s)
        Store::RebuildRuns.plan!(ledger, row[:id], planned + languages.map { |language| stage(language) })
      rescue JSON::ParserError
        nil
      end

      # A projection failed after the rebuild had stamped its row complete:
      # the row reads incomplete again, with the error — `nabu status` and
      # `nabu index doctor` then name the run that did not finish.
      def fail!(ledger, error)
        row = run_row(ledger)
        return if row.nil?

        ledger[Store::RebuildRuns::TABLE].where(id: row[:id]).update(completed_at: nil)
        Store::RebuildRuns.fail!(ledger, row[:id], error)
      end

      # The lanes an incremental run must re-project, with the reason:
      # a lane with no silver rows left in the lemma totals (the index was
      # re-derived whole, or a stage re-derivation rebuilt the lemma table),
      # or a lane whose language a replayed source carries (its slice
      # refresh deleted that source's silver rows and re-applies none).
      # Lanes neither applies to keep their rows untouched.
      def owed(catalog:, fulltext:, languages:, replayed:)
        carried = replayed.flat_map { |slug| Store::DerivationStamp.derived_languages(catalog, slug) || [] }.uniq
        languages.filter_map do |language|
          if !silver_held?(fulltext, language)
            Owed.new(language: language, reason: "the index holds no #{language} silver rows")
          elsif carried.include?(language)
            Owed.new(language: language, reason: "a replayed source carries #{language} passages")
          end
        end
      end

      # Whether the index counts any silver row of +language+: the lemma
      # totals (one row per language and tier, which the projection
      # itself increments), else the frequency table they sum.
      def silver_held?(fulltext, language)
        table = %i[lemma_frequency_totals lemma_frequencies].find { |name| fulltext.table_exists?(name) }
        return false if table.nil?

        !fulltext[table].where(tier: TIER, language: language).empty?
      end
    end
  end
end
