# frozen_string_literal: true

module Nabu
  module Query
    # The kind axis' browse view (P99-3, owner-ruled 2026-09-13): head-grain class
    # counts, the honesty buckets (unmapped / unknown) counted beside —
    # never inside — the classes, and the unclassified remainder
    # announced (sources carrying nothing genre-shaped speak through
    # their postures, not through silence).
    #
    # Reads PRECOMPILED data only (the desk-commands law): the board
    # comes from kind_stats (per-source per-head distinct-doc counts,
    # written by KindBuilder in the projection pass — migration 032) and
    # the library totals from source_stats; grouping the millions of
    # kind facet rows at ask time is exactly what this design refuses.
    # The one exception is the --unmapped worklist, which needs raw-value
    # detail and queries only the unmapped subset. A catalog predating
    # migration 032 returns nil — the CLI renders the honest hint.
    class KindCensus
      ClassRow = Data.define(:head, :documents, :sources)
      UnmappedRow = Data.define(:slug, :raw, :documents)
      SourceRow = Data.define(:slug, :documents)
      # The open-vocabulary worklist: the capped top rows plus the FULL
      # distinct-value count, so a truncated render can announce itself.
      UncoveredWorklist = Data.define(:rows, :total)
      Report = Data.define(:classes, :unmapped_documents, :unknown_documents,
                           :classified_documents, :unclassified_documents,
                           :unclassified_sources, :uncovered_values,
                           :uncovered_documents, :uncovered_sources, :seconds)

      # const: the two honesty buckets are STRUCTURAL, not a census —
      # "unknown" is the one ruled non-class claim (owner ruling 2026-09-13), "unmapped"
      # the machine bucket; a third bucket would be a scheme change.
      # (An open vocabulary's uncovered values are NOT a bucket: they mint
      # no kind row at all — KindBuilder censuses them as UNCOVERED rows
      # in kind_stats, which this view counts apart from every head.)
      BUCKETS = %w[unmapped unknown].freeze
      FACET = Store::KindBuilder::FACET
      UNCOVERED = Store::KindBuilder::UNCOVERED_PREFIX

      def initialize(catalog:)
        @catalog = catalog
      end

      def run
        return nil unless @catalog.table_exists?(:kind_stats)

        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        buckets, classes = head_rows.partition { |row| BUCKETS.include?(row.head) }
        classified = @catalog[:kind_stats].where(head: nil).sum(:documents) || 0
        live = live_documents
        classified_source_ids = class_stats.distinct.select_map(:source_id)
        totals = uncovered_totals
        Report.new(
          classes: classes,
          unmapped_documents: buckets.find { |b| b.head == "unmapped" }&.documents || 0,
          unknown_documents: buckets.find { |b| b.head == "unknown" }&.documents || 0,
          classified_documents: classified,
          unclassified_documents: [live - classified, 0].max,
          unclassified_sources: unclassified_sources(classified_source_ids),
          uncovered_values: uncovered_values.count,
          uncovered_documents: totals.sum(:documents) || 0,
          uncovered_sources: totals.count,
          seconds: Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        )
      end

      # The open-vocabulary worklist: uncovered values by document count
      # per source, largest first, capped at +limit+ (the precompiled
      # kind_stats rows — no facet scan) with the full count beside.
      def uncovered_worklist(limit:)
        return UncoveredWorklist.new(rows: [], total: 0) unless @catalog.table_exists?(:kind_stats)

        rows = uncovered_values
               .join(:sources, id: :source_id)
               .select(Sequel[:sources][:slug].as(:slug), Sequel[:kind_stats][:head].as(:head),
                       Sequel[:kind_stats][:documents].as(:docs))
               .order(Sequel.desc(:docs), :slug, :head)
               .limit(limit)
               .map do |row|
                 UnmappedRow.new(slug: row[:slug], raw: row[:head].delete_prefix(UNCOVERED), documents: row[:docs])
               end
        UncoveredWorklist.new(rows: rows, total: uncovered_values.count)
      end

      # One class family's sources: which sources hold documents of
      # +klass+ and how many each, the largest first — the census row's
      # source count opened up, from the same precompiled kind_stats rows.
      # The rows are kept at the family grain, so a sub-class
      # (funerary/epitaph) is answered by its family. Empty when no source
      # holds the class (or the census is unbuilt).
      def class_sources(klass)
        head = klass.to_s.strip.split("/").first.to_s
        return [] if head.empty? || !@catalog.table_exists?(:kind_stats)

        @catalog[:kind_stats].where(head: head)
                             .join(:sources, id: :source_id)
                             .select(Sequel[:sources][:slug].as(:slug), Sequel[:kind_stats][:documents].as(:docs))
                             .order(Sequel.desc(:docs), :slug)
                             .map { |row| SourceRow.new(slug: row[:slug], documents: row[:docs]) }
      end

      # The curation worklist: every raw value that fell into the
      # unmapped bucket, by document count per source, largest first.
      # Queries the unmapped subset only — bounded by the bucket size.
      def unmapped_worklist
        dataset = @catalog[:document_facets]
                  .where(facet: FACET, value: "unmapped")
                  .join(:documents, id: :document_id)
                  .join(:sources, id: Sequel[:documents][:source_id])
                  .group(Sequel[:sources][:slug], Sequel[:document_facets][:raw])
                  .select(Sequel[:sources][:slug].as(:slug),
                          Sequel[:document_facets][:raw].as(:raw),
                          distinct_count(Sequel[:document_facets][:document_id]).as(:docs))
                  .order(Sequel.desc(:docs), :slug)
        dataset.map { |row| UnmappedRow.new(slug: row[:slug], raw: row[:raw], documents: row[:docs]) }
      end

      private

      # Head families over the precompiled stats: per-source distinct
      # counts are additive across sources (a document has one source),
      # and the source spread is the row count per head.
      def head_rows
        dataset = class_stats
                  .exclude(head: nil)
                  .group(:head)
                  .select(:head,
                          Sequel.function(:sum, :documents).as(:docs),
                          Sequel.function(:count, :source_id).as(:sources))
                  .order(Sequel.desc(:docs), :head)
        dataset.map { |row| ClassRow.new(head: row[:head], documents: row[:docs], sources: row[:sources]) }
      end

      # kind_stats minus the open-vocabulary census rows: the class heads
      # and the NULL-head per-source totals (a NULL head survives the
      # prefix test explicitly — NOT LIKE over NULL is NULL, not true).
      def class_stats
        @catalog[:kind_stats].where(Sequel.|({ head: nil }, ~Sequel.like(:head, "#{UNCOVERED}%")))
      end

      # One row per uncovered value (`uncovered:<raw>`), per source.
      def uncovered_values
        @catalog[:kind_stats].where(Sequel.like(:head, "#{UNCOVERED}_%"))
      end

      # The bare `uncovered:` rows: per-source docs carrying any uncovered value.
      def uncovered_totals
        @catalog[:kind_stats].where(head: UNCOVERED)
      end

      # Library-wide live-document total from source_stats (precompiled
      # at every sync/rebuild — the stats_drift invariant watches it).
      def live_documents
        return 0 unless @catalog.table_exists?(:source_stats)

        @catalog[:source_stats].sum(:live_documents) || 0
      end

      def unclassified_sources(classified_source_ids)
        return 0 unless @catalog.table_exists?(:source_stats)

        @catalog[:source_stats]
          .where(Sequel[:live_documents] > 0) # rubocop:disable Style/NumericPredicate -- SQL expression, not Ruby arithmetic
          .exclude(source_id: classified_source_ids)
          .count
      end

      def distinct_count(column)
        Sequel.function(:count, Sequel.function(:distinct, column))
      end
    end
  end
end
