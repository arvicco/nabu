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
      # +sources+: {source slug => documents}, largest first.
      Holding = Data.define(:lect, :documents, :passages, :sources) do
        def initialize(sources: {}, **) = super
      end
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
        sources = total.zero? ? {} : by_source(catalog, docs)
        Holding.new(lect: lect, documents: total, passages: passages, sources: sources)
      end

      # The node a language CODE names on the card and the curve, with the
      # stored codes whose documents the code's own counts already hold —
      # [node, exclude_codes], or nil. A stage or variety id (hu:old) is its
      # own node; a code the registry resolves onto a stage or variety of
      # an anchor (ohu → hu:old) names that node; a bare anchor (axm) is its
      # own node, its own spellings (every held code resolving to the same
      # anchor: tam and tam-Latn for ta) left to their stored counts — so
      # an anchor card gains only what a rule moved onto it from ANOTHER
      # anchor's code (Calfa's xcl notices ruled onto axm). +lects+: the
      # registry the caller already holds.
      def node_for(catalog, code, lects:)
        return nil unless lects

        code = code.to_s
        own = lects.lect(code)
        id = own ? code : lects.resolve(code)
        match = id && Nabu::Lects.parse_id(id)
        return nil unless match && lects.lect(id)

        staged = match[:stage] || match[:variety]
        return [id, [code]] if staged
        return nil unless own

        [id, ([code] + own_spellings(catalog, id, lects)).uniq]
      end

      def own_spellings(catalog, anchor, lects)
        return [] unless catalog.table_exists?(:source_stats_languages)

        catalog[:source_stats_languages].distinct.select_map(:language).select do |stored|
          resolved = Nabu::Lects.parse_id(lects.resolve(stored).to_s)
          resolved && resolved[:anchor] == anchor
        end
      end

      def by_source(_catalog, docs)
        docs.join(:sources, id: Sequel[:documents][:source_id])
            .group_and_count(Sequel[:sources][:slug].as(:slug))
            .order(Sequel.desc(:count), :slug)
            .to_h { |row| [row[:slug], row[:count]] }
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
