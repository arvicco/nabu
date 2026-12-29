# frozen_string_literal: true

require_relative "catalog_join"
require_relative "language_aliases"
require_relative "lect_filter"
require_relative "place_filter"
require_relative "../store/silver_dates"

module Nabu
  module Query
    # How many documents an active date window left out because their date
    # has ONE bound and that bound lies outside the window (the window rule,
    # CatalogJoin.window_match: "not after 325 CE" answers a window only when
    # the window reaches 325). The reader commands and the assistant's tools
    # say the number, so a window that turned such documents away says so
    # instead of dropping them silently.
    #
    # The count is at DOCUMENT grain and reads the same document-grain
    # filters as the page (source, axis, license, place, --date-basis,
    # script, radius, kind and document facets, --lect, and the language on
    # the document); passage-grain filters and the query term itself are
    # not read, so the number says how many documents of the filtered
    # library the window's rule set apart, not how many of them carry the
    # term. A document counts only when no other dated row of it answers
    # the window.
    #
    # The row read is the row the window reads: without --date-basis, any
    # upstream text-date row (the silver estimates never answer that
    # window, so they never count); under --date-basis, the document's
    # PRIMARY dated row of the named classes (CatalogJoin
    # #primary_date_exists), silver included when silver is named. --lect
    # takes the page's own dispatch (LectFilter): the lect facet once one
    # is materialized, else the (language, source) pairs, read at document
    # grain as "a live passage of the document in one of the pairs".
    #
    # Cost: the candidate rows are the open-ended ones (a few thousand in
    # the whole library), read through the (not_before, not_after) index,
    # and the candidates are re-checked through the page's own document
    # filter in one read.
    class OpenBounds
      include CatalogJoin
      include LectFilter

      # The sentence a surface prints for +count+ left-out documents (the
      # CLI prefixes "note: ").
      def self.sentence(count)
        "#{count.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} #{count == 1 ? 'document' : 'documents'} " \
          "left out: dated only \"not after\" a year past the window's end or \"not before\" a year ahead " \
          "of its start (a one-bound date answers only a window that reaches it)"
      end

      # +lects+: the --lect resolution seam (LectFilter; :auto loads the
      # default registry when the pair path needs it). +places+: the place
      # registry a --place name is resolved through (PlaceFilter; nil reads
      # the catalog's place index alone).
      def initialize(catalog:, lects: :auto, places: nil)
        @catalog = catalog
        @lects = lects
        @places = places
      end

      # The count of documents left out by their one known bound; 0 with no
      # window. +filters+ are the document filters of CatalogJoin
      # #visible_documents (passage-grain keys are accepted and ignored);
      # +lang+ one code or a list (the document's language); +lect+ a raw
      # --lect id (dispatched as the page dispatches it); +hold_out+ the
      # license classes the surface keeps out of its page.
      def left_out(from:, to:, lang: nil, lect: nil, hold_out: nil, **filters)
        return 0 unless from || to

        lang, lect = stage_language(lang, lect)
        filters = filters.merge(lect_filter(lect))
        filters = filters.merge(place: resolved_place(filters[:place])) if filters[:place]
        ids = candidates(from: from, to: to, lang: lang, hold_out: hold_out, filters: filters)
        return 0 if ids.empty?

        kept = visible_documents(**filters, from: from, to: to)
               .where(Sequel[:documents][:id] => ids).select_map(Sequel[:documents][:id])
        (ids - kept).size
      end

      private

      # A raw --place term resolved as the page resolves it
      # (Search#place_resolution): its registered identities beside the
      # name, so the count reads the documents the page reads.
      def resolved_place(place)
        return place unless place.is_a?(String)

        PlaceFilter.resolve(place, catalog: @catalog, places: @places)
      end

      # The documents, under the filters without the window, whose window
      # row (class note) the window turns away by its one bound.
      def candidates(from:, to:, lang:, hold_out:, filters:)
        outside = filters[:date_basis] ? primary_outside(filters[:date_basis], from, to) : any_outside(from, to)
        dataset = visible_documents(**filters, from: nil, to: nil).where(Sequel[:documents][:id] => outside)
        if lang
          codes = Array(lang).flat_map { |code| LanguageAliases.variants(code) }
          dataset = dataset.where(Sequel[:documents][:language] => codes)
        end
        dataset = dataset.exclude(license_expr => hold_out) if hold_out && !hold_out.empty?
        dataset = dataset.where(document_pairs_expr(filters[:lect_pairs])) if filters[:lect_pairs]
        dataset.select_map(Sequel[:documents][:id]).uniq
      end

      # The documents carrying an upstream text-date row the window turns
      # away by its one bound (the any-row window's lane).
      def any_outside(from, to)
        axes = Sequel[:document_axes]
        Store::SilverDates.upstream(@catalog[:document_axes], axes: axes)
                          .where(CatalogJoin.open_bound_outside(axes, from: from, to: to))
                          .where(text_date(axes))
                          .select(axes[:document_id])
      end

      # The documents whose PRIMARY dated row is of +bases+ and is turned
      # away by its one bound (the --date-basis window's lane — silver rows
      # included, as that window reads them).
      def primary_outside(bases, from, to)
        primary = Sequel[:primary_axes]
        @catalog.from(Sequel.as(:document_axes, :primary_axes))
                .where(CatalogJoin.open_bound_outside(primary, from: from, to: to))
                .where(dated_document_grain(primary))
                .where(date_class_expr(primary) => bases)
                .exclude(earlier_dated_row(primary).exists)
                .select(primary[:document_id])
      end

      # The (language, source) pairs at document grain: the document is of
      # a pair's source and holds a live passage in its language. An empty
      # list matches nothing (CatalogJoin#lect_pairs_expr's stance).
      def document_pairs_expr(pairs)
        return { Sequel[:documents][:id] => nil } if pairs.empty?

        Sequel.|(*pairs.map do |language, slug|
          held = @catalog[:passages].where(document_id: Sequel[:documents][:id], language: language,
                                           withdrawn: false)
          Sequel.&({ Sequel[:sources][:slug] => slug }, held.exists)
        end)
      end
    end
  end
end
