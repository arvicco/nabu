# frozen_string_literal: true

# Nabu::MCP::Tools — the label fields every text and entry record carries
# (Query::RecordLabels): the language and lect by name, the family the
# pages colour by, and — on a search hit — the kind and place beside the
# date. A partial of lib/nabu/mcp/tools.rb, the registry that loads it;
# read by nabu_search, nabu_show and nabu_define. Additive: every key is
# present only when held, and existing keys are never touched.
module Nabu
  module MCP
    class Tools
      private

      def record_labels(catalog)
        Query::RecordLabels.new(catalog: catalog, lects: lects_seam, qualities: source_text_qualities)
      end

      # A hit's label fields from its document's facts (+facts+, one
      # RecordLabels#passages row): names, family, lect (with the tier of
      # the ruling behind it, below certain), kind and place.
      def hit_label_fields(labels, language, facts)
        fields = {}
        if facts[:lect]
          fields[:lect] = facts[:lect]
          fields.merge!(LectGloss.payload(facts[:lect_basis], code: language, rules: @lect_rules,
                                                              override_tiers: @lect_override_tiers))
        end
        fields.merge!(labels.names(language, lect: facts[:lect]))
        fields[:kind] = facts[:kind] if facts[:kind]
        fields[:place] = facts[:place] if facts[:place]
        # The source's text-quality label, every label but edited
        # (Nabu::TextQuality.tag): absent on edited text.
        fields[:text_quality] = facts[:text_quality] if facts[:text_quality]
        fields
      end

      # A record's names (+language+, optional +lect+) merged onto +payload+.
      def with_names(labels, payload, language, lect: nil)
        payload.merge(labels.names(language, lect: lect))
      end

      # Dictionary rows (entries or overview lines, symbol-keyed, each with
      # :dictionary and :language) with their labels: the shelf's own lect
      # where its census names one beyond the code, else the entry's
      # language. One census read for the page.
      def with_entry_labels(catalog, rows)
        return rows if rows.empty?

        labels = record_labels(catalog)
        shelves = labels.shelf_lects(rows.map { |row| row[:dictionary] }.compact)
        rows.map do |row|
          lect = shelves[row[:dictionary]]
          row = row.merge(lect: lect) if lect && !row.key?(:lect)
          with_names(labels, row, row[:language], lect: lect)
        end
      end
    end
  end
end
