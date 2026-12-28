# frozen_string_literal: true

module Nabu
  module Store
    # The chronological census rollup (`nabu list --by-date`, the site's
    # dates page): one precompiled row per (source, century) in date_census
    # (migration 064) — the source's dated live documents whose EARLIEST
    # bound falls in that century, and how many of them span more than one
    # century. The live tally envelopes every document-grain axis row
    # (millions) in Ruby, about 7-11 s on the live library; the reader sums
    # a few thousand rows instead (the desk-commands law).
    #
    # The tally is the Query::Century doctrine at census grain: upstream
    # rows only (silver estimates never count), document-grain only
    # (passage_seq_from NULL — annal/entry runs never double-count a
    # document), live documents only, a document's several rows enveloped
    # to min/max first and bucketed by the earliest bound.
    #
    # Derived by construction: f(document_axes + documents). Written
    # wholesale at the end of TimelineBuilder.rebuild! (both rebuild
    # flavours and builders:refresh run it), per source after a sync. An
    # EMPTY table means "never built" (migration 064 creates it empty on a
    # live catalog): readers then count live, and the per-source refresh
    # does nothing — one source's rows alone would read as the whole
    # library's census.
    module DateCensus
      module_function

      TABLE = :date_census

      # Wholesale recompute. Returns the row count; a pre-064 catalog is a
      # clean no-op.
      def rebuild!(catalog:)
        return 0 unless catalog.table_exists?(TABLE)

        rows = rows_for(tally(catalog))
        # Counted first, replaced in one transaction in the write window
        # (BuilderWrite). An empty census is legitimate: it follows the
        # axis rows just written (the timeline's own write guards them).
        BuilderWrite.replace!(catalog, builder: "date census", rows: -> { catalog[TABLE] }, allow_empty: true) do
          catalog[TABLE].delete
          catalog[TABLE].multi_insert(rows)
        end
        rows.size
      end

      # Drop and re-derive the rows of the named sources (SyncRunner's
      # post-load seam: the synced source plus any source whose dates a
      # cross-source lane derives from it). Unknown slugs contribute
      # nothing; a never-built (empty) table is left alone.
      def refresh_sources!(catalog:, slugs:)
        return 0 unless built?(catalog)

        ids = catalog[:sources].where(slug: slugs).select_map(:id)
        return 0 if ids.empty?

        rows = rows_for(tally(catalog, source_ids: ids))
        catalog.transaction do
          catalog[TABLE].where(source_id: ids).delete
          catalog[TABLE].multi_insert(rows)
        end
        rows.size
      end

      # Present and filled — the reader's switch.
      def built?(catalog)
        catalog.table_exists?(TABLE) && !catalog[TABLE].empty?
      end

      # [{slug:, century:, documents:, multi_century:}] from the rollup.
      def rows(catalog)
        catalog[TABLE].join(:sources, id: :source_id)
                      .select(Sequel[:sources][:slug], Sequel[TABLE][:century],
                              Sequel[TABLE][:documents], Sequel[TABLE][:multi_century])
                      .all
      end

      # The live tally: { [source_id, century] => [documents, multi_century] },
      # optionally scoped to +source_ids+.
      def tally(catalog, source_ids: nil)
        counts = Hash.new { |hash, key| hash[key] = [0, 0] }
        dated_document_rows(catalog, source_ids).each do |row|
          century = century_of(row[:year]) or next

          cell = counts[[row[:source_id], century]]
          cell[0] += 1
          low = century_of(row[:nb])
          high = century_of(row[:na])
          cell[1] += 1 if low && high && low != high
        end
        counts
      end

      # One row per dated live document: its source, the earliest of its
      # bounds, and the envelope.
      def dated_document_rows(catalog, source_ids = nil)
        axes = Sequel[:document_axes]
        documents = Sequel[:documents]
        dataset = SilverDates.upstream(catalog[:document_axes], axes: axes)
                             .join(:documents, id: axes[:document_id])
                             .where(documents[:withdrawn] => false, axes[:passage_seq_from] => nil)
                             .where(Sequel.~(axes[:not_before] => nil) | Sequel.~(axes[:not_after] => nil))
        dataset = dataset.where(documents[:source_id] => source_ids) if source_ids
        dataset.group(axes[:document_id]).select do
          [max(documents[:source_id]).as(:source_id),
           min(Sequel.function(:coalesce, axes[:not_before], axes[:not_after])).as(:year),
           min(axes[:not_before]).as(:nb), max(axes[:not_after]).as(:na)]
        end
      end

      # nil for nil years AND for a defective year-0 row (the builders
      # reject year 0, but a census must never crash on one).
      def century_of(year)
        year.nil? || year.zero? ? nil : Nabu::Timeline.century_index(year)
      end

      def rows_for(counts)
        counts.map do |(source_id, century), (documents, multi)|
          { source_id: source_id, century: century, documents: documents, multi_century: multi }
        end
      end

      private_class_method :dated_document_rows, :rows_for
    end
  end
end
