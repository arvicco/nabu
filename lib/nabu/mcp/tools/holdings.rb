# frozen_string_literal: true

# Nabu::MCP::Tools — the holdings answers of nabu_list: the census of
# sources (browse "sources", the bare `nabu list` under the headings of
# `nabu list --sources`) and one source's card (browse "card", the bare
# `nabu list SOURCE`). A partial of lib/nabu/mcp/tools.rb, the registry
# that loads it; Query::List answers both, as it does for the command.
module Nabu
  module MCP
    class Tools
      private

      # Every source this box shows (the enabled set, the owner's shelves,
      # catalogue orphans — nabu_status's rule), slug order, each with its
      # heading on the map of sources. A held-out licence class is named on
      # its row, its counts aggregate only, as nabu_status gives them. A
      # description is cut at 300 characters (the card gives it whole).
      # +tier+ (core or print) keeps the sources of that index tier, as
      # the command's --tier does.
      def list_sources_payload(catalog, tier: nil)
        query = Query::List.new(catalog: catalog)
        groups = query.source_groups
        heading = groups.flat_map { |group, lines| lines.map { |line| [line.slug, group] } }.to_h
        described = groups.flat_map(&:last).to_h { |line| [line.slug, line.description] }
        census = query.census.select { |row| enabled_row?(row.slug) && source_in_tier?(row.slug, tier) }
        rows = census.map do |row|
          { source: row.slug, group: heading[row.slug], documents: row.docs, passages: row.passages,
            entries: row.entries, dictionaries: row.dictionaries, languages: row.languages,
            license_classes: row.license_classes, withdrawn: row.withdrawn,
            description: described[row.slug] && truncate(described[row.slug]) }.compact
        end
        shown = rows.map { |row| row[:group] }.uniq
        { type: "list", browse: "sources", total: rows.size, groups: groups.map(&:first) & shown, rows: rows,
          note: "counts are live documents and passages (withdrawn ones apart); a source under a private " \
                "or restricted licence is counted here and never opened" }
      end

      # Is +slug+ in index tier +tier+ (nil: every tier)? A source the
      # registry does not name, or names no tier for, is core.
      def source_in_tier?(slug, tier)
        return true if tier.nil?

        registry = resolve(@registry)
        entry = registry.respond_to?(:[]) ? registry[slug] : nil
        (entry.respond_to?(:tier) && entry.tier ? entry.tier : SourceRegistry::DEFAULT_TIER) == tier
      end

      # One source's card: identity, description, licence, counts, the
      # passages per language (each language named), the dictionaries, the
      # dated span and the facets.
      def list_card_payload(catalog, slug)
        card = Query::List.new(catalog: catalog).card(slug)
        labels = record_labels(catalog)
        {
          type: "list", browse: "card", source: card.slug, name: card.name, description: card.description,
          license: card.license_text, license_classes: card.license_classes,
          documents: card.docs, passages: card.passages, entries: card.entries,
          withdrawn: card.withdrawn, retired: card.retired,
          languages: card.languages.map do |language, passages|
            { language: language, passages: passages }.merge(labels.names(language).slice(:language_name))
          end,
          dictionaries: card.dictionaries.map(&:to_h),
          dated: card.dated && { documents: card.dated.docs, from: card.dated.min, to: card.dated.max },
          facets: card.facets.map { |facet| { facet: facet.facet, values: facet.values, documents: facet.docs } },
          collections: card.collections
        }.compact
      end
    end
  end
end
