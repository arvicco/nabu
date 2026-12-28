# frozen_string_literal: true

require_relative "sibling_families"

module Nabu
  module Query
    # One work's other editions, and the choice among them: the sibling
    # resolution `show --parallel` (Query::Parallel) and the sibling arm of
    # `search --translations` (Query::SiblingTranslationSearch) share.
    #
    # A work is what the registry's `siblings:` declarations say it is
    # (SiblingFamilies): CTS editions are the work urn + "." + one edition
    # token (the work urn itself is never a document); the urn:nabu families
    # are the bare work document + its "-" variants. The candidates are read
    # as a urn RANGE on the documents' unique urn index — `work.` up to
    # `work/`, `work-` up to `work.` (the next code points) — never a LIKE,
    # which SQLite answers by scanning every document (0.64 s on the live
    # catalogue, 2026-12-24). The range is case-sensitive where LIKE was
    # not; urns are minted in one case.
    #
    # Choice: the work's OWN document outranks its variants when it
    # qualifies (bs1-tr-eng → sl resolves to the critical bs1, not the
    # highest-sorting -tr-slv); otherwise the highest version wins
    # (numeric then letter on the trailing token: eng10 > eng2).
    class SiblingEdition
      def initialize(catalog:, families: SiblingFamilies.default)
        @catalog = catalog
        @families = families
      end

      # The chosen sibling of +document+ ({id:, urn:, language:} at least)
      # among the editions whose language is in +languages+ (when given)
      # and not in +except_languages+ (when given), the document itself
      # excluded — or nil (no family, no qualifying edition). +work_only+
      # accepts only the work's own document. +prefer+ (a predicate on a
      # row), when given and met by any qualifying edition, narrows the
      # choice to the editions that meet it before the rule above applies
      # (show --parallel: the editions that carry the queried passage). An
      # Array of predicates is tried in order, the first one any edition
      # meets narrowing the choice (show --parallel: the passage, then the
      # document's own citation keys).
      def find(document, languages: nil, except_languages: nil, work_only: false, prefer: nil)
        work, candidates = candidates(document.fetch(:urn))
        return nil if candidates.nil?

        # The language conditions filter in Ruby: as WHERE terms they let
        # SQLite's planner prefer the documents.language index over the urn
        # range and walk every Greek document (2.3 s a page, measured
        # 2026-12-24). A work's editions are a handful of rows.
        rows = candidates.select(:id, :urn, :title, :language).all.select do |row|
          row.fetch(:urn) != document.fetch(:urn) &&
            (languages.nil? || languages.include?(row.fetch(:language))) &&
            (except_languages.nil? || !except_languages.include?(row.fetch(:language)))
        end
        Array(prefer).each do |predicate|
          preferred = rows.select { |row| predicate.call(row) }
          next if preferred.empty?

          rows = preferred
          break
        end
        own = rows.find { |row| row.fetch(:urn) == work }
        return own if own || work_only

        rows.max_by { |row| version_key(row.fetch(:urn)) }
      end

      # The languages +document+'s work is held in besides its own, in the
      # catalogue's order of the work's editions (upstream's column order
      # for an aligned source), [] for a urn with no work notion.
      def languages(document)
        _work, candidates = candidates(document.fetch(:urn))
        return [] if candidates.nil?

        # Sorted in Ruby: an ORDER BY id would let the planner walk the
        # primary key instead of the urn range (the note on #find).
        rows = candidates.select(:id, :language).all.sort_by { |row| row.fetch(:id) }
        rows.map { |row| row.fetch(:language) }.uniq - [document.fetch(:language)]
      end

      # Every edition of +document+'s work in +language+ (the document
      # itself included when it is one), highest version first; [] for a
      # urn with no work notion.
      def editions(document, language:)
        _work, candidates = candidates(document.fetch(:urn))
        return [] if candidates.nil?

        candidates.select(:id, :urn, :title, :language).all
                  .select { |row| row.fetch(:language) == language }
                  .sort_by { |row| version_key(row.fetch(:urn)) }.reverse
      end

      # Whether +document+ belongs to a CTS work (dotted editions, no bare
      # work document).
      def cts?(document) = @families.match(document.fetch(:urn))&.family == :cts

      # Whether +document+ is its work's own document (the bare work of a
      # urn:nabu family) — an original by construction, never a variant.
      def work_document?(document)
        match = @families.match(document.fetch(:urn))
        !match.nil? && match.family != :cts && match.work == document.fetch(:urn)
      end

      private

      # [work urn, dataset of the documents sharing it], or nil for a urn
      # with no work notion (no declared family).
      def candidates(urn)
        match = @families.match(urn)
        return nil if match.nil?

        work = match.work
        documents = @catalog[:documents]
        if match.family == :cts
          [work, documents.where((Sequel[:urn] >= "#{work}.") & (Sequel[:urn] < "#{work}/"))]
        else
          variants = Sequel.&(Sequel[:urn] >= "#{work}-", Sequel[:urn] < "#{work}.")
          [work, documents.where(Sequel.|({ urn: work }, variants))]
        end
      end

      # Order siblings by trailing version token, numeric before letter.
      def version_key(urn)
        match = urn.match(/(?<digits>\d+)(?<letter>[a-z]?)\z/)
        match ? [1, match[:digits].to_i, match[:letter], urn] : [0, 0, "", urn]
      end
    end
  end
end
