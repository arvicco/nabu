# frozen_string_literal: true

require_relative "../query/date_basis"

module Nabu
  module Export
    # The per-page axis read every table shares (P121-1): one indexed
    # document_axes query for a page of document ids, folded into one
    # summary per document.
    #
    # == The date envelope (one row's bounds, never a fabricated hull)
    #
    # A document may carry several timeline rows (several dating lanes, a
    # chronicle's passage-grain annals, a place-only or artifact-script
    # lane). The exported envelope is the PRIMARY dated row — document
    # grain only (passage_seq_from NULL), at least one bound present,
    # ranked by class (Nabu::Query::DateBasis::RANK: composition, lifetime,
    # artifact, attributed, edition, then the silver lane — P122-1: an estimate is the envelope
    # only where no upstream date exists, and then ships with date_class
    # "silver"), the earliest by coalesce(not_before,
    # not_after), then row id — the rule `nabu show` renders and `search
    # --date-basis` filters on, so an export never disagrees with the card. Its
    # bounds ship verbatim (signed historical years, no year 0; a NULL
    # bound is open-ended), with the precision, the minting lane
    # (axis_source) and the upstream date string beside them. date_class
    # ships as stored (required since migration 058); a NULL on a pre-058
    # catalog is the source's own artifact/typed date and exports as
    # "artifact". Place is the first document-grain row carrying any place
    # field, skipping role-labeled place lanes
    # (Store::TimelineBuilder.role_axis_sources — a received or sender
    # place would ship here without its role); a document whose only
    # places are role places exports none. artifact_script is the first
    # row carrying one.
    module Axes
      Summary = Data.define(:not_before, :not_after, :precision, :date_class, :date_basis, :date_raw,
                            :place_name, :place_ref, :place_lat, :place_lon, :artifact_script)

      EMPTY = Summary.new(**Summary.members.to_h { |member| [member, nil] })

      ARTIFACT_CLASS = "artifact"

      UNDATED = { not_before: nil, not_after: nil, precision: nil, date_class: nil, date_basis: nil,
                  date_raw: nil }.freeze

      COLUMNS = %i[document_id id not_before not_after precision date_class axis_source date_raw
                   place_name place_ref place_lat place_lon artifact_script].freeze

      module_function

      # { document_id => Summary } for +ids+; documents without a
      # document-grain axis row are absent (callers fall back to EMPTY).
      def by_document(catalog, ids)
        return {} if ids.empty? || !catalog.table_exists?(:document_axes)

        rows = catalog[:document_axes].where(document_id: ids, passage_seq_from: nil)
                                      .order(:document_id, :id).select(*COLUMNS).all
        rows.group_by { |row| row[:document_id] }.transform_values { |group| summarize(group) }
      end

      def summarize(rows)
        dated = rows.select { |row| row[:not_before] || row[:not_after] }
                    .min_by do |row|
                      [Nabu::Query::DateBasis.rank(row), row[:not_before] || row[:not_after], row[:id]]
                    end
        roles = Store::TimelineBuilder.role_axis_sources
        place = rows.find do |row|
          (row[:place_name] || row[:place_ref] || row[:place_lat]) && !roles.include?(row[:axis_source])
        end
        Summary.new(**date_fields(dated), **place_fields(place),
                    artifact_script: rows.filter_map { |row| row[:artifact_script] }.first)
      end

      def date_fields(row)
        return UNDATED unless row

        { not_before: row[:not_before], not_after: row[:not_after], precision: row[:precision],
          date_class: row[:date_class] || ARTIFACT_CLASS, date_basis: row[:axis_source], date_raw: row[:date_raw] }
      end

      def place_fields(row)
        { place_name: row&.dig(:place_name), place_ref: row&.dig(:place_ref),
          place_lat: row&.dig(:place_lat), place_lon: row&.dig(:place_lon) }
      end
      private_class_method :summarize, :date_fields, :place_fields
    end
  end
end
