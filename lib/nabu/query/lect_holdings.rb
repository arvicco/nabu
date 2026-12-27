# frozen_string_literal: true

module Nabu
  module Query
    # What a registry node (a stage, a variety) holds: the live documents
    # whose materialized lect resolution is the node or lies under it, and
    # their live passages in the document's own language.
    #
    # The resolution read is the lect facet (Store::LectFacets: one
    # document_facets row, facet "lect", per document whose resolution
    # differs from its stored code) — the ONE place the library keeps a
    # document's stage, whoever reached it: a date band (rule:date-band),
    # a facet or dates rule, a source override, the codemap, a hand
    # ruling. Search's lect filter, the language card's ladder and the
    # lect census read the same rows; nothing here re-resolves.
    #
    # "Under" is the lect filter's prefix law (LanguageStage.under?): the
    # node itself, or the node followed by a stage, variety, script or
    # orthography joint — hu:old holds hu:old~latn, never hu:older.
    #
    # +exclude_codes+: documents stored under these codes are left out —
    # a caller that already counts them by their stored code (the
    # yardstick's own-code totals, the card's corpus line) never counts
    # them twice. Indexed reads only (the facet's value index, passages
    # by document) — the node's own documents, never a library scan.
    module LectHoldings
      Holding = Data.define(:lect, :documents, :passages)
      FACET = "lect"
      # const: the lect id grammar's joints after an anchor or stage (Lects::ID_PATTERN)
      JOINTS = %w[: / ~ @].freeze

      module_function

      def count(catalog, lect, exclude_codes: [])
        lect = lect.to_s
        return Holding.new(lect: lect, documents: 0, passages: 0) unless catalog.table_exists?(:document_facets)

        docs = documents(catalog, lect, exclude_codes)
        total = docs.count
        passages =
          if total.zero?
            0
          else
            catalog[:passages].join(:documents, id: :document_id)
                              .where(Sequel[:passages][:document_id] => docs.select(Sequel[:documents][:id]),
                                     Sequel[:passages][:withdrawn] => false)
                              .where(Sequel[:passages][:language] => Sequel[:documents][:language])
                              .count
          end
        Holding.new(lect: lect, documents: total, passages: passages)
      end

      def documents(catalog, lect, exclude_codes)
        escaped = catalog.dataset.escape_like(lect)
        value = Sequel[:document_facets][:value]
        under = JOINTS.map { |joint| Sequel.like(value, "#{escaped}#{joint}%") }
        scope = catalog[:documents].join(:document_facets, document_id: :id)
                                   .where(Sequel[:document_facets][:facet] => FACET,
                                          Sequel[:documents][:withdrawn] => false)
                                   .where(Sequel.|({ value => lect }, *under))
        codes = Array(exclude_codes)
        codes.empty? ? scope : scope.exclude(Sequel[:documents][:language] => codes)
      end
    end
  end
end
