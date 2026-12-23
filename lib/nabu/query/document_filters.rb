# frozen_string_literal: true

require_relative "date_basis"
require_relative "lect_filter"
require_relative "search"

module Nabu
  module Query
    # The document filters of text search — the date window, --date-basis,
    # --place, the facets (the kind family among them), --lect, --script
    # and --within — resolved for the lemma and proximity lanes exactly as
    # Search resolves them (Search#search_filters), so one filter means one
    # thing on every lane. Host contract: @catalog, @fulltext, @lects (the
    # LectFilter seam) and @places (the nabu-places seam); a resolved
    # --place leaves its lane line in @place_note.
    module DocumentFilters
      include LectFilter

      # The keys that make a filter hash document-filtered.
      KEYS = %i[from to place facets script within date_basis lect_target lect_pairs].freeze

      # nil, or the --place lane note of the last resolution
      # (Search#place_note's line).
      attr_reader :place_note

      private

      # The CatalogJoin keyword hash for one run: the raw surface args
      # resolved once through Search's own seams (place identities, the
      # script tag, the radius) plus the date-basis class list and the
      # lect dispatch.
      def resolved_filters(lang:, license:, source:, sources:, loans:, from: nil, to: nil, place: nil,
                           facets: nil, lect: nil, script: nil, within: nil, date_basis: nil)
        helper = search_helper if place.is_a?(String) || script || within
        if place.is_a?(String)
          resolved_place = helper.place_resolution(place)
          @place_note = helper.place_note
        else
          resolved_place = place
        end
        { lang: lang, license: license, source: source, sources: sources, loans: loans,
          from: from, to: to, place: resolved_place, facets: facets.nil? || facets.empty? ? nil : facets,
          script: helper&.script_code(script), within: helper&.within_spec(within),
          date_basis: DateBasis.parse(date_basis) }.merge(lect_filter(lect))
      end

      # One resolution point for every surface (Search#place_resolution,
      # #script_code, #within_spec).
      def search_helper
        Search.new(catalog: @catalog, fulltext: @fulltext, lects: @lects, places: @places)
      end

      def document_filters?(filters)
        KEYS.any? { |key| filters[key] }
      end
    end
  end
end
