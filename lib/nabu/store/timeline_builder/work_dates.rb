# frozen_string_literal: true

require_relative "../../timeline"
require_relative "../../work_dates"

module Nabu
  module Store
    module TimelineBuilder
      # The work-date lane: a classical work's OWN composition date — the
      # year a speech was delivered, a play produced, a poem composed —
      # from the cited table config/work_dates.yml (Nabu::WorkDates), keyed
      # by CTS work urn. The CTS editions otherwise carry only their print
      # year (class edition) and the concordance lanes' AUTHOR dating (the
      # author's life or century, class composition), so without this lane
      # the First Catilinarian reads "106–43 BCE" and the Aeneid "70–19 BCE".
      #
      # Every original-language document (grc for greekLit, lat for
      # latinLit) whose urn names a tabled work — any edition, any source:
      # perseus-latin, perseus-greek, first1k-greek, the treebanks, cllg,
      # csel — gains one row: axis_source "work-dates", date_class
      # "composition", the table's envelope, date_raw naming the basis, the
      # span and the citation. Query::DateBasis ranks this lane ahead of
      # every other composition row, so the work's date is the document's
      # primary date; the author-era and edition rows stay beside it.
      # Catalog-only (urns + language + the ruled table): rebuild-safe.
      module WorkDates
        AXIS_SOURCE = "work-dates"
        DATE_CLASS = "composition"
        BATCH = 2_000

        module_function

        # {source slug => rows minted}.
        def build(catalog:, table: Nabu::WorkDates.default)
          return {} if table.nil?

          slugs = catalog[:sources].select_hash(:id, :slug)
          counts = Hash.new(0)
          claimed = claimed(table)
          rows = table.rows.flat_map do |work|
            documents(catalog, work, claimed).map do |id, source_id|
              counts[slugs.fetch(source_id, source_id.to_s)] += 1
              row(id, work)
            end
          end
          rows.each_slice(BATCH) { |slice| catalog[:document_axes].multi_insert(slice) }
          counts.sort.to_h
        end

        # The per-source seam: a sync of a source holding CTS urns re-derives
        # the whole (small) lane; any other slug is a no-op. Rows minted.
        def refresh_source!(catalog:, slug:, table: Nabu::WorkDates.default)
          return 0 if table.nil?

          source_id = catalog[:sources].where(slug: slug).get(:id)
          return 0 if source_id.nil?

          # The sources holding CTS urns, read off the urn index (a few
          # thousand index entries; filtering by source_id first would walk
          # every document of a large non-CTS source).
          cts_sources = catalog[:documents].where { (urn >= "urn:cts:") & (urn < "urn:cts;") }
                                           .distinct.select_map(:source_id)
          return 0 unless cts_sources.include?(source_id) || sibling_slugs(table).include?(slug)

          rederive!(catalog: catalog, table: table)
        end

        # Drop and re-mint the lane (the `nabu layer work-dates` command).
        def rederive!(catalog:, table: Nabu::WorkDates.default)
          catalog[:document_axes].where(axis_source: AXIS_SOURCE).delete
          build(catalog: catalog, table: table).values.sum
        end

        # The slugs the table's siblings name ("urn:nabu:<slug>:…").
        def sibling_slugs(table)
          table.rows.flat_map(&:siblings).filter_map { |urn| urn.split(":")[2] }.uniq
        end

        # {document urn => work urn} of every exact sibling: a document the
        # table names as one work's sibling is that work, whatever number its
        # own urn carries (an upstream file numbered as the wrong work).
        def claimed(table)
          table.rows.each_with_object({}) do |work, map|
            work.siblings.each { |urn| map[urn] = work.urn unless urn.end_with?("*") }
          end
        end

        # [document id, source id] of every live original-language document
        # of +work+: the CTS editions (an index range on urn — the work's
        # prefix up to the character after ".") and the siblings (an exact
        # urn, or a "*" prefix range), the language kept in Ruby — a LIKE on
        # it would steer the planner onto the language index (a scan of
        # every Latin document per work, measured on the live catalog).
        def documents(catalog, work, claimed = {})
          ranges = [[work.prefix, "#{work.prefix.chomp('.')}/"]] +
                   work.siblings.map do |urn|
                     urn.end_with?("*") ? [urn.chomp("*"), "#{urn.chomp('*')}\u{10FFFF}"] : urn
                   end
          found = ranges.flat_map { |range| live(catalog, range) }
          found.select { |_, _, language, urn| own?(work, language, urn, claimed) }
               .map { |id, source_id, _, _| [id, source_id] }.uniq
        end

        # An original-language document no other work names as its sibling.
        def own?(work, language, urn, claimed)
          language.to_s.start_with?(work.language) && claimed.fetch(urn, work.urn) == work.urn
        end

        def live(catalog, range)
          documents = catalog[:documents].where(withdrawn: false)
          documents = if range.is_a?(Array)
                        low, high = range
                        documents.where { (urn >= low) & (urn < high) }
                      else
                        documents.where(urn: range)
                      end
          documents.select_map(%i[id source_id language urn])
        end

        def row(document_id, work)
          span = Nabu::Timeline.format_span(work.not_before, work.not_after)
          raw = "#{work.basis} #{span} — the work's date (#{work.citation})"
          { document_id: document_id, not_before: work.not_before, not_after: work.not_after, precision: nil,
            date_class: DATE_CLASS, axis_source: AXIS_SOURCE, date_raw: raw }
        end
      end
    end
  end
end
