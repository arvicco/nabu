# frozen_string_literal: true

require_relative "catalog_join"
require_relative "language_aliases"
require_relative "../store/silver_dates"

module Nabu
  module Query
    # How many documents an active date window left out because their date
    # has ONE bound and that bound lies outside the window (the window rule,
    # CatalogJoin.window_match: "not after 325 CE" answers a window only when
    # the window reaches 325). The reader commands say the number in their
    # footer, so a window that turned such documents away says so instead of
    # dropping them silently.
    #
    # The count is at DOCUMENT grain and reads the same document-grain
    # filters as the page (source, axis, license, place, --date-basis,
    # script, radius, kind and document facets, the lect target, and the
    # language on the document); passage-grain filters and the query term
    # itself are not read, so the number says how many documents of the
    # filtered library the window's rule set apart, not how many of them
    # carry the term. A document counts only when no other dated row of it
    # answers the window. Cost: the candidate rows are the open-ended ones
    # (a few thousand in the whole library), read through the
    # (not_before, not_after) index, and the candidates are re-checked
    # through the page's own document filter in one read.
    class OpenBounds
      include CatalogJoin

      def initialize(catalog:)
        @catalog = catalog
      end

      # The count of documents left out by their one known bound; 0 with no
      # window. +filters+ are the document filters of CatalogJoin
      # #visible_documents (passage-grain keys are accepted and ignored).
      def left_out(from:, to:, lang: nil, **filters)
        return 0 unless from || to

        ids = candidates(from: from, to: to, lang: lang, filters: filters)
        return 0 if ids.empty?

        kept = visible_documents(**filters, from: from, to: to)
               .where(Sequel[:documents][:id] => ids).select_map(Sequel[:documents][:id])
        (ids - kept).size
      end

      private

      # The documents, under the filters without the window, carrying an
      # upstream text-date row the window turns away by its one bound.
      def candidates(from:, to:, lang:, filters:)
        axes = Sequel[:document_axes]
        outside = Store::SilverDates.upstream(@catalog[:document_axes], axes: axes)
                                    .where(CatalogJoin.open_bound_outside(axes, from: from, to: to))
                                    .where(text_date(axes))
                                    .select(axes[:document_id])
        dataset = visible_documents(**filters, from: nil, to: nil).where(Sequel[:documents][:id] => outside)
        dataset = dataset.where(Sequel[:documents][:language] => LanguageAliases.variants(lang)) if lang
        dataset.select_map(Sequel[:documents][:id]).uniq
      end
    end
  end
end
