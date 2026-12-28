# frozen_string_literal: true

module Nabu
  module Query
    # The parts of a page of dictionary entries (Query::Define), read once
    # for the whole page: one statement per kind — senses, citations,
    # cross-references, facets — for every entry the page renders, the
    # cited works' editions in one read, and every candidate passage a
    # citation could resolve to checked in one read. The per-entry reads
    # stay the path for an entry no page prefetched (a single `show` of an
    # entry urn), so both paths render the same entry the same way.
    module DefinePage
      # Bound on the works one edition read names, and on the passage urns
      # one existence read lists (SQLite's expression depth and the
      # statement's length).
      # const: a statement-size bound, not a census
      WORKS_PER_READ = 200
      # const: a statement-size bound, not a census
      URNS_PER_READ = 2_000

      private

      # Read the parts of +ids+ (entry row ids) for the page. Later
      # build_result calls for these ids read from what is held here.
      def prefetch_parts(ids)
        ids = ids.uniq
        return if ids.empty?

        citations = page_citation_rows(ids)
        editions = page_editions(citations.values.flatten.filter_map { |row| row[:cts_work] }.uniq)
        @page = {
          senses: page_senses(ids), citations: citations, crossrefs: page_crossrefs(ids),
          facets: page_facets(ids), editions: editions,
          existing: page_existing(citations, editions)
        }
        @etymons.prefetch(ids)
      end

      # Whether the page holds the parts of +id+.
      def paged?(id) = @page ? @page[:citations].key?(id) : false

      # The held part of +kind+ for +id+ (+empty+ where the entry has
      # none), or the block's per-entry read.
      def page_part(kind, id, empty)
        return @page[kind].fetch(id, empty) if paged?(id) && @page[kind]

        yield
      end

      def page_senses(ids)
        return {} unless senses_table?

        grouped(@catalog[:dictionary_senses].where(dictionary_entry_id: ids)
                                            .order(:dictionary_entry_id, :seq)
                                            .select(:dictionary_entry_id, :seq, :label, :path, :level, :gloss))
          .transform_values { |rows| rows.to_h { |row| [row.fetch(:seq), row] } }
      end

      def page_citation_rows(ids)
        columns = %i[dictionary_entry_id urn_raw cts_work citation label]
        columns << :sense_seq if senses_table?
        out = grouped(@catalog[:dictionary_citations].where(dictionary_entry_id: ids)
                                                     .order(:dictionary_entry_id, :seq).select(*columns))
        ids.each { |id| out[id] ||= [] }
        out
      end

      def page_crossrefs(ids)
        return {} unless crossrefs_table?

        grouped(crossref_dataset.where(Sequel[:dictionary_crossrefs][:dictionary_entry_id] => ids)
                                .order(Sequel[:dictionary_crossrefs][:dictionary_entry_id],
                                       Sequel[:dictionary_crossrefs][:seq])
                                .select_append(Sequel[:dictionary_crossrefs][:dictionary_entry_id]))
          .transform_values { |rows| rows.map { |row| Define::CrossrefView.new(**row) } }
      end

      # nil where facets_for would answer per entry (no entry_id index: the
      # unknown/empty rule is per entry), else {id => [FacetView]}.
      def page_facets(ids)
        return {} unless @catalog.table_exists?(:entry_facets)
        return nil unless entry_facet_index?

        @catalog[:entry_facets]
          .join(:entry_facet_values, id: Sequel[:entry_facets][:value_id])
          .where(Sequel[:entry_facets][:entry_id] => ids)
          .order(Sequel[:entry_facets][:entry_id], Sequel[:entry_facet_values][:facet],
                 Sequel[:entry_facet_values][:value])
          .select_map([Sequel[:entry_facets][:entry_id], Sequel[:entry_facet_values][:facet],
                       Sequel[:entry_facet_values][:value], Sequel[:entry_facet_values][:ref]])
          .reject { |_id, facet, _value, _ref| FacetMap.key_facet?(facet) }
          .each_with_object({}) do |(id, facet, value, ref), out|
            (out[id] ||= []) << Define::FacetView.new(facet: facet, value: value, ref: ref)
          end
      end

      # {work => edition urns} for every cited work (#editions_of's rule
      # and order), document-urn works in one read, CTS works by their
      # prefix in reads of WORKS_PER_READ.
      def page_editions(works)
        documents, prefixes = works.partition { |work| document_urn?(work) }
        out = {}
        unless documents.empty?
          held = @catalog[:documents].where(urn: documents, withdrawn: false).select_map(:urn).to_set
          documents.each { |work| out[work] = held.include?(work) ? [work] : [] }
        end
        prefixes.each_slice(WORKS_PER_READ) do |slice|
          likes = slice.map { |work| Sequel.like(:urn, "#{work.gsub(/[%_]/) { |ch| "\\#{ch}" }}.%") }
          rows = @catalog[:documents].where(Sequel.|(*likes)).where(withdrawn: false).select_map(%i[urn language])
          slice.each do |work|
            out[work] = rows.select { |urn, _| urn.start_with?("#{work}.") }
                            .sort_by { |urn, language| [language == "eng" ? 1 : 0, urn] }
                            .map(&:first)
          end
        end
        out
      end

      # The live passage urns among every candidate the page's citations
      # (+citations+, {entry id => rows in order}) could resolve to
      # (#resolve's candidates, continuations read within each entry).
      def page_existing(citations, editions)
        candidates = citations.values.flat_map { |rows| with_previous(rows) }.flat_map do |row|
          work = row[:cts_work]
          next [] if work.nil? || row[:citation].nil?

          urns = editions.fetch(work, [])
          candidate_forms(work, row[:citation], previous: row[:previous]).flat_map do |form|
            urns.map { |urn| "#{urn}:#{form}" }
          end
        end.uniq
        candidates.each_slice(URNS_PER_READ).with_object(Set.new) do |slice, out|
          @catalog[:passages].where(urn: slice, withdrawn: false).select_map(:urn).each { |urn| out << urn }
        end
      end

      # Rows grouped by their entry id, the id column dropped.
      def grouped(dataset)
        dataset.all.group_by { |row| row.delete(:dictionary_entry_id) }
      end
    end
  end
end
