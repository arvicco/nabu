# frozen_string_literal: true

require_relative "../normalize"
require_relative "lemma_form_index"
require_relative "../store/lemma_rollup"
require_relative "language_aliases"
require_relative "form_tables"

module Nabu
  module Query
    # From a form to its lemma: `nabu lemma tulit --lang lat` answers that
    # tulit is a form of fero, with how many passages carry the spelling,
    # the lemma's attestations in the language and where they come from.
    #
    # Every read is precompiled (the desk-commands law):
    #
    # - the corpus lemma index's surface-form table (Store::LemmaForms) —
    #   per (folded lemma, folded form) the passages whose lemma rows carry
    #   that spelling — read through its form-keyed index, one range per
    #   folded key. Without that index the answer is an honest :unindexed,
    #   never a walk of the table;
    # - the catalog's lemma rollup (Store::LemmaRollup) for each candidate
    #   lemma: its attestations per language and grade (gold = verified
    #   annotation, silver = automatic) and the sources behind them. With a
    #   language, a candidate the rollup never attests in that language is
    #   dropped — the surface-form table is not keyed by language, so its
    #   passage count is the spelling's count across every language;
    # - the published Sanskrit form–lemma table (nabu-data, precompiled in
    #   db/form-tables.sqlite3 — Query::FormTables), with its part of
    #   speech, when the lane is fresh and the scope admits Sanskrit.
    #
    # The query folds like `lemma` and `search --lemma` (Normalize.query_forms
    # plus the language's own fold). An ambiguous form lists every lemma
    # with its counts, most-attested spelling first.
    class FormOf
      # One lemma the spelling belongs to. +passages+: passages whose lemma
      # rows carry the spelling under this lemma (every language);
      # +attestations+: { language => { "gold" => n, "silver" => n } } of
      # the lemma in the scope; +sources+: the top source slugs.
      Candidate = Data.define(:lemma, :key, :passages, :attestations, :sources) do
        def gold = attestations.values.sum { |grades| grades.fetch("gold", 0) }
        def silver = attestations.values.sum { |grades| grades.fetch("silver", 0) }
        def languages = attestations.keys
      end

      # One row of a published form–lemma table.
      Published = Data.define(:table, :lemma, :pos, :count)

      # +status+ :ok | :not_held (no lemma carries the spelling) |
      # :unindexed (the surface-form table or its form index is absent).
      Result = Data.define(:status, :form, :language, :candidates, :published, :notes, :seconds) do
        def found? = status == :ok
        def lemmas = candidates.map(&:lemma) | published.map(&:lemma)

        # The corpus candidates other than the typed word itself (a word
        # that is a lemma AND, spelled so, a form of others).
        def others
          folded = Nabu::Normalize.query_forms(form.to_s)
          candidates.reject { |candidate| folded.include?(candidate.key) }
        end

        # "fero (695 passages), tollo (1)" — the unit on the first only.
        def listing(rows = others)
          rows.each_with_index.map do |candidate, index|
            unit = if index.zero?
                     " #{candidate.passages == 1 ? 'passage' : 'passages'}"
                   else
                     ""
                   end
            "#{candidate.lemma} (#{FormOf.delimit(candidate.passages)}#{unit})"
          end.join(", ")
        end
      end

      def self.delimit(number) = number.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

      # const: render ceiling on candidate lemmas — a UX bound (an
      # ambiguous spelling rarely has more), not a corpus claim
      MAX_CANDIDATES = 12
      # const: render ceiling on the sources named per lemma
      TOP_SOURCES = 3

      INDEX_HINT = "the lemma index's form lookup is not built on this box — " \
                   "`bundle exec rake index:lemma_form_index` builds it (seconds; the next rebuild builds it too)"
      STALE_NOTE = "the surface-form table is flagged stale, so a count may lag the latest sync — " \
                   "`nabu index maintain` settles it"

      def initialize(catalog:, fulltext:, form_tables: nil)
        @catalog = catalog
        @fulltext = fulltext
        @form_tables = form_tables
      end

      def run(form, language: nil)
        started = clock
        keys = folded_keys(form, language)
        notes = []
        published = published_rows(form, language, notes)
        unless LemmaFormIndex.present?(@fulltext)
          status = published.empty? ? :unindexed : :ok
          return result(status, form, language, [], published, notes + [INDEX_HINT], started)
        end

        notes << STALE_NOTE unless Store::LemmaForms.usable?(@fulltext)
        candidates = corpus_candidates(keys, language)
        status = candidates.empty? && published.empty? ? :not_held : :ok
        result(status, form, language, candidates, published, notes, started)
      end

      private

      def result(status, form, language, candidates, published, notes, started)
        Result.new(status: status, form: form, language: language, candidates: candidates,
                   published: published, notes: notes, seconds: clock - started)
      end

      def folded_keys(form, language)
        keys = Nabu::Normalize.query_forms(form.to_s)
        keys |= LanguageAliases.variants(language).map { |code| Nabu::Normalize.search_form(form, language: code) }
        keys.map(&:strip).reject(&:empty?).uniq
      end

      def corpus_candidates(keys, language)
        pairs = LemmaFormIndex.lemmas_of(@fulltext, keys)
        return [] if pairs.empty?

        rows = rollup_rows(pairs.map(&:first), language)
        by_lemma = rows.group_by { |row| row[:lemma] }
        slugs = source_slugs(rows)
        kept = pairs.select { |lemma, _| language.nil? || by_lemma.key?(lemma) }
        kept.first(MAX_CANDIDATES).map do |lemma, passages|
          own = by_lemma.fetch(lemma, [])
          Candidate.new(lemma: display_lemma(lemma), key: lemma, passages: passages,
                        attestations: attestations(own), sources: top_sources(own, slugs))
        end
      end

      def rollup_rows(lemmas, language)
        table = Store::LemmaRollup::LEMMA_TABLE
        return [] unless @catalog.table_exists?(table)

        ds = @catalog[table].where(lemma: lemmas)
        ds = ds.where(language: LanguageAliases.variants(language)) if language
        ds.group(:lemma, :language, :grade, :source_id)
          .select(:lemma, :language, :grade, :source_id, Sequel.function(:sum, :occurrences).as(:n))
          .all
      end

      def attestations(rows)
        rows.each_with_object({}) do |row, out|
          grades = (out[row[:language]] ||= Hash.new(0))
          grades[row[:grade]] += row[:n]
        end
      end

      def source_slugs(rows)
        ids = rows.map { |row| row[:source_id] }.uniq
        ids.empty? ? {} : @catalog[:sources].where(id: ids).as_hash(:id, :slug)
      end

      def top_sources(rows, slugs)
        rows.group_by { |row| row[:source_id] }
            .map { |id, group| [slugs.fetch(id, id.to_s), group.sum { |row| row[:n] }] }
            .sort_by { |slug, n| [-n, slug] }
            .first(TOP_SOURCES).map(&:first)
      end

      # The lemma as the lemma index stores it unfolded (λέγω, not λεγω):
      # the first row of its postings range — one indexed read.
      def display_lemma(folded)
        table = Store::Indexer::LEMMA_TABLE
        return folded unless @fulltext.table_exists?(table)

        @fulltext[table].where(lemma_folded: folded).get(:lemma_raw) || folded
      end

      # The published Sanskrit table, when its precompiled lane is fresh
      # and the scope admits Sanskrit; a stale or unbuilt lane under an
      # explicit Sanskrit scope is named, never read whole.
      def published_rows(form, language, notes)
        return [] if @form_tables.nil?
        return [] if language && !LanguageAliases.variants(language).include?("san")

        resolver = @form_tables.resolver("san")
        if resolver.nil?
          state = @form_tables.status("san")
          if language && state != :no_source
            notes << "the published Sanskrit form–lemma table is #{state} — " \
                     "`#{FormTables::BUILD_COMMAND}` builds it"
          end
          return []
        end

        resolver.lookup(form).map do |candidate|
          Published.new(table: "nabu-data form–lemma (san)", lemma: candidate.lemma, pos: candidate.pos,
                        count: candidate.count)
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
