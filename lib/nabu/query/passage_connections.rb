# frozen_string_literal: true

require_relative "cited_by"

module Nabu
  module Query
    # What the read page's side panel says about a passage beside its
    # links, read once for every surface — the links tool
    # (`coverage`, `cited_by_dictionaries`) and `nabu links` on the command
    # line:
    #
    # - #coverage: the passage's source, and the link-mining runs whose
    #   scope names that source, its document or the urn itself; covered
    #   false says no run has read this text for links, so an empty list
    #   proves nothing;
    # - #cited_by: the dictionary entries whose citations point at the
    #   passage (Query::CitedBy), entries of the +withheld+ licence
    #   classes left out of the list and the count.
    class PassageConnections
      # +source+ the slug, +covered+ whether any run named it, +scopes+ the
      # scopes that did (sorted).
      Coverage = Data.define(:source, :covered, :scopes)

      # +entries+ (CitedBy::Entry, at most the limit) of +total+.
      CitedEntries = Data.define(:entries, :total)

      def initialize(catalog:, journal:)
        @catalog = catalog
        @journal = journal
      end

      # A Coverage for the passage or document at +urn+; nil when the
      # catalogue does not hold the urn.
      def coverage(urn)
        held = holding(urn)
        return nil if held.nil?

        names = [held[:slug], held[:document], urn]
        scopes = @journal ? @journal[:link_runs].distinct.select_map(:scope) : []
        scopes = scopes.select { |scope| names.include?(scope) || urn.start_with?("#{scope}:") }
        Coverage.new(source: held[:slug], covered: !scopes.empty?, scopes: scopes.sort)
      end

      # The entries citing +urn+, at most +limit+, without the +withheld+
      # licence classes.
      def cited_by(urn, limit:, withheld: [])
        entries = CitedBy.new(catalog: @catalog).run(urn, limit: CitedBy::CANDIDATE_CAP).entries
        entries = entries.reject { |entry| withheld.include?(entry.license_class) } unless withheld.empty?
        CitedEntries.new(entries: entries.first(limit), total: entries.size)
      end

      private

      def holding(urn)
        select = [Sequel[:sources][:slug].as(:slug), Sequel[:documents][:urn].as(:document)]
        @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                           .join(:sources, id: Sequel[:documents][:source_id])
                           .where(Sequel[:passages][:urn] => urn).select(*select).first ||
          @catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                              .where(Sequel[:documents][:urn] => urn).select(*select).first
      end
    end
  end
end
