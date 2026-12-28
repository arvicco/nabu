# frozen_string_literal: true

# Nabu::MCP::Tools — the fields the read page's side panel of parallels
# and links draws from, shared by nabu_links, nabu_parallels and nabu_show
# (one code path for the page and the assistant): the label fields of a
# counterpart named by urn, whether a link-mining run has covered a
# passage's source, the dictionary entries citing a passage
# (Query::CitedBy), and the translator each edition states. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it. Additive: every key
# is present only when held, and existing keys are never touched.
module Nabu
  module MCP
    class Tools
      private

      # +records+ (symbol-keyed, each with :urn and :language) with the
      # label fields of what each urn names — a passage or a document: its
      # language and lect by name, family, date, kind and place; a
      # dictionary entry: its language by name. A record whose urn the
      # catalogue no longer holds is returned untouched. A handful of
      # keyed reads for the whole list.
      def with_urn_labels(catalog, records)
        return records if records.empty?

        labels = record_labels(catalog)
        urns = records.map { |record| record[:urn] }.compact.uniq
        facts = labels.passages(urns)
        rest = urns - facts.keys
        unless rest.empty?
          ids = catalog[:documents].where(urn: rest).select_hash(:urn, :id)
          by_id = labels.documents(ids.values)
          ids.each { |urn, id| facts[urn] = by_id.fetch(id, {}) }
        end
        records.map { |record| urn_label_record(labels, record, facts) }
      end

      def urn_label_record(labels, record, facts)
        language = record[:language]
        return record if language.nil?

        fact = facts[record[:urn]]
        return with_names(labels, record, language) if fact.nil?

        fields = hit_label_fields(labels, language, fact)
        fields[:date] = fact[:date] if fact[:date]
        record.merge(fields.reject { |key, _| record.key?(key) })
      end

      # {source:, covered:, scopes:} for the passage or document at +urn+:
      # its source, and the link-mining runs whose scope names that source,
      # that document or the urn itself. covered false says that no run has
      # read this text for links, so an empty list proves nothing; nil when
      # the catalogue does not hold the urn.
      def links_coverage(catalog, journal, urn)
        held = catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                 .join(:sources, id: Sequel[:documents][:source_id])
                                 .where(Sequel[:passages][:urn] => urn)
                                 .select(Sequel[:sources][:slug].as(:slug), Sequel[:documents][:urn].as(:document))
                                 .first
        held ||= catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                                    .where(Sequel[:documents][:urn] => urn)
                                    .select(Sequel[:sources][:slug].as(:slug), Sequel[:documents][:urn].as(:document))
                                    .first
        return nil if held.nil?

        names = [held[:slug], held[:document], urn]
        scopes = journal[:link_runs].distinct.select_map(:scope).select do |scope|
          names.include?(scope) || urn.start_with?("#{scope}:")
        end
        { source: held[:slug], covered: !scopes.empty?, scopes: scopes.sort }
      end

      # {entries:, total:} — the dictionary entries whose citations point at
      # the passage (Query::CitedBy), each with its labels; entries of a
      # held-out licence class left out (and out of the count) unless
      # +include_restricted+.
      def cited_by_dictionaries(catalog, urn, limit:, include_restricted:)
        result = Query::CitedBy.new(catalog: catalog).run(urn, limit: Query::CitedBy::CANDIDATE_CAP)
        entries = result.entries
        unless include_restricted
          entries = entries.reject { |entry| EXCLUDED_LICENSE_CLASSES.include?(entry.license_class) }
        end
        rows = entries.first(limit).map do |entry|
          { urn: entry.urn, headword: entry.headword, dictionary: entry.dictionary,
            dictionary_title: entry.dictionary_title, language: entry.language,
            license_class: entry.license_class, label: entry.label, gloss: entry.gloss }.compact
        end
        { entries: with_entry_labels(catalog, rows), total: entries.size }
      end

      # The works block's other holdings (nabu_show `works`), each with the
      # translator its document states — Murray's Iliad named beside
      # Butler's on the read page — present-only.
      def with_holding_translators(catalog, works)
        found = translators_of(catalog, works.flat_map { |work| work[:others].map { |other| other[:urn] } })
        return works if found.empty?

        works.map do |work|
          work.merge(others: work[:others].map do |other|
            found[other[:urn]] ? other.merge(translator: found[other[:urn]]) : other
          end)
        end
      end

      # The parallel record's other translations (other_counterparts
      # entries naming a translator's document), each with `passage`: its
      # passage at the citation the shown translation's first row stands
      # at, where that edition holds one — the read page opens it.
      def with_translation_passages(catalog, payload)
        editions = Array(payload[:other_counterparts]).select { |entry| entry[:urn] && entry[:translator] }
        return payload if editions.empty?

        suffixes = translation_suffixes(payload)
        candidates = editions.to_h { |entry| [entry[:urn], suffixes.map { |suffix| "#{entry[:urn]}:#{suffix}" }] }
        held = catalog[:passages].where(urn: candidates.values.flatten).select_map(:urn).to_set
        payload.merge(other_counterparts: payload[:other_counterparts].map do |entry|
          passage = candidates.fetch(entry[:urn], []).find { |urn| held.include?(urn) }
          passage ? entry.merge(passage: passage) : entry
        end)
      end

      # The citations to look for: the shown translation's first line's
      # own, then the original's.
      def translation_suffixes(payload)
        right = payload.dig(:right, :urn).to_s
        row = Array(payload[:rows]).find { |candidate| candidate[:right] } || Array(payload[:rows]).first
        return [] if row.nil?

        own = row.dig(:right, :urn).to_s
        [own.start_with?("#{right}:") ? own.delete_prefix("#{right}:") : nil, row[:suffix]].compact.uniq
      end

      # { document urn => the translator its metadata states } for +urns+;
      # a document stating none is absent. One read for the list.
      def translators_of(catalog, urns)
        return {} if urns.empty?

        catalog[:documents].where(urn: urns.uniq).exclude(metadata_json: nil).select_map(%i[urn metadata_json])
                           .each_with_object({}) do |(urn, metadata), found|
          translator = JSON.parse(metadata)["translator"]
          found[urn] = translator if translator.is_a?(String) && !translator.strip.empty?
        rescue JSON::ParserError
          next
        end
      end
    end
  end
end
