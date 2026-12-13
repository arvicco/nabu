# frozen_string_literal: true

require "json"

module Nabu
  module Query
    # The read side of the work registry (Store::WorkRegistry): which work a
    # document holds and what else holds it, a work found by any title or
    # identifier its holdings carry, and the citation a passage sits at —
    # shared by `nabu align` (Query::WorkAlign), `search --by-work` and the
    # `nabu show` work line.
    #
    # == The citation of a passage
    #
    # A CTS passage urn is its citation (`…perseus-grc2:1.1` is line 1.1).
    # Sentence-grain sources keep the line elsewhere, declared per source in
    # CITATION_PATHS: Diorisis in the annotation "location", GLAUx on the
    # first token's "line". Anything else cites by its urn tail.
    class Works
      CITATION_PATHS = { "diorisis" => "$.location", "glaux" => "$.tokens[0].line" }.freeze
      # The order holdings render in.
      # const: the registry's four roles in display order, not a corpus claim
      ROLE_ORDER = %w[edition translation excerpt witness].freeze

      # One other holding of a work, as the show line names it.
      Holding = Data.define(:document_id, :urn, :title, :language, :source_slug, :role, :license_class)
      # A document's place in a work: the work, this document's role and
      # the work's other holdings.
      Membership = Data.define(:key, :title, :role, :others)
      # One search hit standing for its work and citation, with the hits it
      # stands for (+others+); title/citation nil for a hit in no work.
      Group = Data.define(:hit, :key, :title, :citation, :others)
      # A registered work.
      Work = Data.define(:id, :key, :title, :language)

      def self.available?(catalog) = Store::WorkRegistry.available?(catalog)

      # A citation as typed, folded: "1:1" → "1.1".
      def self.normalize_citation(text) = text.to_s.strip.tr(":", ".")

      def initialize(catalog:)
        @catalog = catalog
      end

      def available? = self.class.available?(@catalog)

      # The works a name or identifier names (exactly, after the title fold).
      def find(name)
        return [] unless available?

        folded = Store::WorkRegistry.fold(name)
        return [] if folded.empty?

        @catalog[Store::WorkRegistry::WORKS]
          .where(Sequel.like(:names, "%\n#{folded}\n%")) # the fold leaves letters, digits and "-" only
          .order(:key).all.map { |row| work(row) }
      end

      # The work a document holds through its own identifiers (its witness
      # memberships aside), or nil.
      def work_of(document_id)
        return nil unless available?

        row = @catalog[Store::WorkRegistry::HOLDINGS].join(Store::WorkRegistry::WORKS, id: :work_id)
                                                     .where(document_id: document_id).exclude(role: "witness")
                                                     .order(Sequel[:works][:key]).first
        row && work(row)
      end

      # Every live holding of +work_id+, in role order.
      def holdings(work_id)
        @catalog[Store::WorkRegistry::HOLDINGS]
          .join(:documents, id: :document_id)
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:work_documents][:work_id] => work_id, Sequel[:documents][:withdrawn] => false)
          .select(Sequel[:documents][:id].as(:document_id), Sequel[:documents][:urn], Sequel[:documents][:title],
                  Sequel[:documents][:language], Sequel[:sources][:slug].as(:source_slug),
                  Sequel[:work_documents][:role],
                  Sequel.function(:coalesce, Sequel[:documents][:license_override],
                                  Sequel[:sources][:license_class]).as(:license_class))
          .all.map { |row| Holding.new(**row) }
              .sort_by do |holding|
          [ROLE_ORDER.index(holding.role) || ROLE_ORDER.size, holding.source_slug,
           holding.urn]
        end
      end

      # The works +document_urn+ belongs to, each with its other holdings.
      def memberships(document_urn)
        return [] unless available?

        id = @catalog[:documents].where(urn: document_urn).get(:id)
        return [] if id.nil?

        @catalog[Store::WorkRegistry::HOLDINGS].join(Store::WorkRegistry::WORKS, id: :work_id)
                                               .where(document_id: id).order(Sequel[:works][:key]).all.map do |row|
          Membership.new(key: row.fetch(:key), title: row.fetch(:title), role: row.fetch(:role),
                         others: holdings(row.fetch(:work_id)).reject { |holding| holding.document_id == id })
        end
      end

      # The citation each passage urn sits at within its document:
      # urn => [document_id, citation]. Unknown urns are absent.
      def citations(passage_urns)
        rows = @catalog[:passages].join(:documents, id: :document_id)
                                  .join(:sources, id: Sequel[:documents][:source_id])
                                  .where(Sequel[:passages][:urn] => passage_urns)
                                  .select(Sequel[:passages][:urn], Sequel[:passages][:annotations_json],
                                          Sequel[:documents][:id].as(:document_id),
                                          Sequel[:documents][:urn].as(:document_urn), Sequel[:sources][:slug])
                                  .all
        rows.to_h do |row|
          [row.fetch(:urn), [row.fetch(:document_id), citation(row)]]
        end
      end

      # Hits grouped one per (work, citation), in hit order: the first hit
      # of a group stands for it; a hit in no work stands alone.
      def group(hits)
        cited = available? ? citations(hits.map(&:urn)) : {}
        works = {}
        groups = {}
        hits.each do |hit|
          document_id, cite = cited[hit.urn]
          held = document_id && (if works.key?(document_id)
                                   works[document_id]
                                 else
                                   works[document_id] =
                                     work_of(document_id)
                                 end)
          key = held && cite ? [held.id, cite] : [:hit, hit.urn]
          if (group = groups[key]) then group.others << hit
          else groups[key] = Group.new(hit: hit, key: held&.key, title: held&.title,
                                       citation: held && cite, others: [])
          end
        end
        groups.values
      end

      private

      def work(row)
        Work.new(id: row.fetch(:work_id, row.fetch(:id)), key: row.fetch(:key),
                 title: row.fetch(:title), language: row.fetch(:language))
      end

      def citation(row)
        path = CITATION_PATHS[row.fetch(:slug)]
        if path
          value = begin
            JSON.parse(row.fetch(:annotations_json).to_s).dig(*path.delete_prefix("$.").split(".").flat_map do |part|
              dig_keys(part)
            end)
          rescue JSON::ParserError
            nil
          end
          return value && self.class.normalize_citation(value)
        end
        tail = row.fetch(:urn).delete_prefix("#{row.fetch(:document_urn)}:")
        tail == row.fetch(:urn) ? nil : tail
      end

      # "tokens[0]" → ["tokens", 0]
      def dig_keys(part)
        name, index = part.match(/\A([^\[]+)(?:\[(\d+)\])?\z/).captures
        index ? [name, index.to_i] : [name]
      end
    end
  end
end
