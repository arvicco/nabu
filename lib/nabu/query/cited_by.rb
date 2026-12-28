# frozen_string_literal: true

require_relative "define"

module Nabu
  module Query
    # The dictionary entries whose citations point at one passage — the
    # read page's "cited in dictionaries", and the links tool's
    # `cited_by_dictionaries`. Read backwards from the passage, decided
    # forwards: the candidate rows are found by the passage's work and its
    # citation (the cts_work index), and a row counts only when the entry's
    # own citation list resolves it to THIS passage, or to the same line of
    # another edition in the same language (Query::Define's
    # #resolve_citation, the one rule) — so the classical book.chapter.
    # section fallback, a verse edition's quarter-verses and the
    # original-before-translation preference hold the same both ways.
    #
    # Query-time over the catalogue (dictionary_citations is derived data,
    # rebuilt with the shelves); nothing is mined or stored.
    class CitedBy
      # One citing entry: its urn (which the read screen opens), headword,
      # the dictionary by slug and title, the dictionary's language, the
      # licence class of its source, the citation as the dictionary prints
      # it (+label+) and the entry's short gloss (nil when none).
      Entry = Data.define(:urn, :headword, :dictionary, :dictionary_title, :language, :license_class,
                          :label, :gloss)

      # +entries+ in dictionary then headword order, at most the limit;
      # +total+ every citing entry.
      Result = Data.define(:entries, :total)

      EMPTY = Result.new(entries: [], total: 0)

      DEFAULT_LIMIT = 20
      # const: a work cited at one line rarely carries more rows than this;
      # a bound on rows read for one passage, not a corpus census.
      CANDIDATE_CAP = 2000

      def initialize(catalog:)
        @catalog = catalog
      end

      def run(urn, limit: DEFAULT_LIMIT)
        return EMPTY unless @catalog.table_exists?(:dictionary_citations)

        held = @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                  .where(Sequel[:passages][:urn] => urn)
                                  .select(Sequel[:documents][:urn].as(:document),
                                          Sequel[:passages][:language].as(:language))
                                  .first
        return EMPTY if held.nil? || !urn.start_with?("#{held[:document]}:")

        suffix = urn.delete_prefix("#{held[:document]}:")
        rows = cited_here(candidates(held[:document], suffix), urn, suffix, held[:language])
        firsts = rows.uniq { |row| row.fetch(:dictionary_entry_id) }
        entries = entries_of(firsts)
        Result.new(entries: entries.first(limit), total: entries.size)
      end

      private

      # The rows whose citation resolves to this passage, or to the same line
      # (the same citation) of another edition in the same language — a
      # citation names the line, and the resolution's choice among copies of
      # one language is only an order; a translation is never claimed.
      def cited_here(rows, urn, suffix, language)
        resolver = Define.new(catalog: @catalog)
        resolved = rows.to_h { |row| [row, resolver.resolve_citation(row)] }
        copies = resolved.values.compact.uniq.reject { |other| other == urn }
                                             .select { |other| other.end_with?(":#{suffix}") }
        same = @catalog[:passages].where(urn: copies, language: language).select_map(:urn).to_set
        rows.select { |row| resolved[row] == urn || same.include?(resolved[row]) }
      end

      # The rows whose work is this document (a document-urn work) or the
      # CTS work it is an edition of, and whose citation could resolve to
      # +suffix+: the citation itself, the verse it is a quarter of, or a
      # book.chapter.section reading as book.section.
      def candidates(document_urn, suffix)
        works = [document_urn]
        works << document_urn.sub(/\.[^.:]+\z/, "") if document_urn.start_with?("urn:cts:")
        forms = [suffix]
        forms << suffix[0...-1] if suffix.match?(/\d[a-d]\z/)
        match = Sequel.expr(citation: forms)
        parts = suffix.split(".")
        if parts.size == 2
          pattern = "#{escape(parts.first)}.%.#{escape(parts.last)}"
          match = Sequel.|(match, Sequel.like(:citation, pattern))
        end
        @catalog[:dictionary_citations].where(cts_work: works.uniq).where(match)
                                       .order(:dictionary_entry_id, :seq).limit(CANDIDATE_CAP)
                                       .select(:dictionary_entry_id, :cts_work, :citation, :label).all
      end

      def escape(text)
        text.gsub(/[\\%_]/) { |ch| "\\#{ch}" }
      end

      def entries_of(rows)
        return [] if rows.empty?

        label = rows.to_h { |row| [row.fetch(:dictionary_entry_id), row.fetch(:label)] }
        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .join(:sources, id: Sequel[:dictionaries][:source_id])
          .where(Sequel[:dictionary_entries][:id] => label.keys, Sequel[:dictionary_entries][:withdrawn] => false)
          .select(Sequel[:dictionary_entries][:id].as(:id), Sequel[:dictionary_entries][:urn].as(:urn),
                  Sequel[:dictionary_entries][:headword].as(:headword),
                  Sequel[:dictionary_entries][:gloss].as(:gloss),
                  Sequel[:dictionaries][:slug].as(:dictionary), Sequel[:dictionaries][:title].as(:title),
                  Sequel[:dictionaries][:language].as(:language), Sequel[:sources][:license_class].as(:license_class))
          .all
          .sort_by { |row| [row.fetch(:title), row.fetch(:headword), row.fetch(:urn)] }
          .map do |row|
            Entry.new(urn: row.fetch(:urn), headword: row.fetch(:headword), dictionary: row.fetch(:dictionary),
                      dictionary_title: row.fetch(:title), language: row.fetch(:language),
                      license_class: row.fetch(:license_class), label: label.fetch(row.fetch(:id)),
                      gloss: row[:gloss])
          end
      end
    end
  end
end
