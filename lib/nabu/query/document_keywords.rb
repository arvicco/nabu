# frozen_string_literal: true

require_relative "association"
require_relative "../normalize"
require_relative "../store/indexer"
require_relative "../store/fts5_tokens"
require_relative "lemma_witness"

module Nabu
  module Query
    # `nabu keywords --of URN … --against-of URN …`: the lemmas
    # characteristic of a set of documents against another set, read from
    # the lemma index (passage_lemmas: one row per distinct lemma in a
    # passage), so the unit is the lemma attestation — a lemma repeated
    # inside one passage counts once, on both sides alike, as in the rollup
    # the other keywords read. Exact: every passage of both sides is read.
    # Measured by Query::Association's G² (Dunning 1993) and log ratio
    # (Hardie 2014), ranked by G² or by the log ratio (then only where G²
    # reaches 3.84); commoner in A only; --min attestations in A.
    #
    # A document with no lemma layer is read in another edition of the
    # same book that has one, when the alignment registry knows the two are
    # the same text (Query::LemmaWitness); +lemmas_from+ names each such
    # edition. Only where a side still has no lemma are both sides read as
    # word forms.
    class DocumentKeywords
      # const: ids read per statement (SQLite bound-parameter comfort)
      SLICE = 2_000
      # const: the grades a reading counts — equivalence keys are never attestation
      GRADES = %w[gold silver].freeze
      # const: G² at p < 0.05, one degree of freedom
      SIGNIFICANT = 3.84

      Side = Data.define(:urns, :documents, :passages, :attestations)
      Row = Data.define(:lemma, :count_a, :rate_a, :count_b, :rate_b, :log_likelihood, :log_ratio)
      # +unit+ :attestations (lemmas) or :words (word forms, read where a
      # side carries no lemma: the text as the search index tokenizes it,
      # every running word, each shown in its commonest written spelling).
      # +lemmas_from+ { asked urn => LemmaWitness::Choice } for the
      # documents whose lemmas were read in another edition.
      Result = Data.define(:status, :a, :b, :measure, :min, :rows, :candidates, :missing, :unit, :seconds,
                           :lemmas_from)

      # +alignments+ an AlignmentRegistry (nil: no edition stands in for
      # another).
      def initialize(catalog:, fulltext:, alignments: nil)
        @catalog = catalog
        @fulltext = fulltext
        @spelled = {}
        @witness = LemmaWitness.new(catalog: catalog, fulltext: fulltext, registry: alignments) if alignments
      end

      def run(of:, against:, measure: "ll", min: 5, limit: 20)
        started = clock
        missing = (of + against).reject { |urn| @catalog[:documents].where(urn: urn).any? }
        lemmas_from = missing.empty? ? stand_ins(of + against) : {}
        (a, freq_a), (b, freq_b) = [of, against].map { |urns| read(urns, lemmas_from) }
        unit = :attestations
        if [a, b].any? { |side| side.attestations.zero? } && missing.empty?
          (a, freq_a), (b, freq_b) = [of, against].map { |urns| read_words(urns) }
          unit = :words
          lemmas_from = {}
        end
        head = { a: a, b: b, measure: measure, min: min, missing: missing, unit: unit, lemmas_from: lemmas_from }
        if missing.any? || [a, b].any? { |side| side.attestations.zero? }
          return Result.new(status: missing.any? ? :missing : :empty, rows: [], candidates: 0,
                            seconds: clock - started, **head)
        end

        rows = score(freq_a, freq_b, a.attestations, b.attestations, min, measure)
        Result.new(status: :ok, rows: rows.first(limit), candidates: rows.size, seconds: clock - started, **head)
      end

      private

      # { urn => Choice } of the documents of +urns+ with no lemma that
      # another edition of the same book stands in for.
      def stand_ins(urns)
        return {} unless @witness

        urns.each_with_object({}) do |urn, out|
          next if @witness.lemmatized?(urn)

          choice = @witness.find(urn)
          out[urn] = choice if choice
        end
      end

      def read(urns, lemmas_from = {})
        documents = @catalog[:documents].where(urn: urns.map { |urn| lemmas_from[urn]&.urn || urn }).select_map(:id)
        ids = @catalog[:passages].where(document_id: documents, withdrawn: false).select_map(:id)
        counts = Hash.new(0)
        ids.each_slice(SLICE) do |slice|
          @fulltext[Store::Indexer::LEMMA_TABLE].where(passage_id: slice, tier: GRADES)
                                                .select(:lemma_folded, :lemma_raw).each do |row|
            key = row[:lemma_folded]
            next unless Store::Indexer::WORD_LEMMA.match?(key)

            counts[key] += 1
            @spelled[key] ||= Nabu::Normalize.nfc(row[:lemma_raw].to_s)
          end
        end
        [Side.new(urns: urns, documents: documents.size, passages: ids.size, attestations: counts.values.sum), counts]
      end

      # Word forms of the documents: every running word, counted in the
      # index's tokens; the shown spelling is the commonest written word
      # that folds to the token.
      def read_words(urns)
        documents = @catalog[:documents].where(urn: urns).select_map(:id)
        rows = @catalog[:passages].where(document_id: documents, withdrawn: false)
                                  .select_map(%i[text text_search language])
        tokens = Store::Fts5Tokens.new
        counts = Hash.new(0)
        tokens.streams(rows.map { |row| row[1] }).each { |stream| stream.each { |token| counts[token] += 1 } }
        written = rows.flat_map { |text, _, language| text.to_s.scan(/[\p{L}\p{M}]+/).map { |word| [word, language] } }
                      .tally
        folded = tokens.fold(written.keys.map do |word, language|
          Nabu::Normalize.search_form(word, language: language)
        end)
        written.keys.zip(folded).sort_by { |key, _| -written[key] }.each do |(word, _), token|
          @spelled[token] ||= Nabu::Normalize.nfc(word) if token
        end
        tokens.close
        [Side.new(urns: urns, documents: documents.size, passages: rows.size, attestations: counts.values.sum), counts]
      end

      def score(freq_a, freq_b, size_a, size_b, min, measure)
        rows = freq_a.filter_map do |key, count_a|
          count_b = freq_b[key]
          next if count_a < min || count_a * size_b <= count_b * size_a

          ll = Association.keyness_log_likelihood(count_a, count_b, size_a, size_b)
          next if measure == "logratio" && ll < SIGNIFICANT

          Row.new(lemma: @spelled.fetch(key, key), count_a: count_a, rate_a: Association.per_million(count_a, size_a),
                  count_b: count_b, rate_b: Association.per_million(count_b, size_b), log_likelihood: ll,
                  log_ratio: Association.log_ratio(count_a, count_b, size_a, size_b))
        end
        rows.sort_by { |row| [-(measure == "logratio" ? row.log_ratio : row.log_likelihood), row.lemma] }
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
