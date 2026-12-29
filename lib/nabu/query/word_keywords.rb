# frozen_string_literal: true

require_relative "association"
require_relative "word_scope"

module Nabu
  module Query
    # `nabu keywords --of A --against B`: the words characteristic of one
    # part of the library against another, counted in the full-text
    # index's own tokens (Query::WordScope — a document, a source, a
    # language, under a tier and a date window).
    #
    # == What is counted
    #
    # Each side's word list is read from its passages, tokenized by the
    # index's own tokenizer: every passage of a side that holds
    # SIDE_SAMPLE passages or fewer (exact), otherwise a uniform sample of
    # SIDE_SAMPLE of them drawn with the seed — the side is then that
    # sample: its counts, rates and size are the sample's, and the answer
    # gives the whole side's size beside it. A word list for a whole
    # language cannot be read at question time (Greek alone holds 205
    # million words), and the index keeps no list per language: a table of
    # every word's count per language and source would be built from the
    # index's per-token record of the whole library (nine billion tokens),
    # far past what a builder refresh may cost.
    #
    # == The measures (Query::Association)
    #
    # Log-likelihood G² (Dunning 1993) and the log ratio (Hardie 2014),
    # always both. Ranked by G² (the default) or by the log ratio, which
    # then keeps only words whose G² reaches 3.84 (p < 0.05) — Hardie's own
    # advice, a ratio read only where the difference is sure. Only words
    # commoner in A than in B are keywords of A, and only those with --min
    # occurrences in A.
    class WordKeywords
      DEFAULT_LIMIT = 20
      # const: the default floor on A's occurrences — a reading choice, not a corpus claim
      DEFAULT_MIN = 5
      DEFAULT_MEASURE = "ll"
      # const: passages read per side before a seeded sample stands for it — sized to the reader budget
      SIDE_SAMPLE = 4_000
      # const: the seed a sample uses when none is named — any fixed number, so a run repeats
      DEFAULT_SEED = 1
      # const: G² at p < 0.05, one degree of freedom (Hardie 2014's filter under a log-ratio ranking)
      SIGNIFICANT = 3.84

      # +word+ as A's passages read write it most often, +token+ the index token.
      Row = Data.define(:word, :count_a, :rate_a, :count_b, :rate_b, :log_likelihood, :log_ratio, :token) do
        def initialize(token: nil, **) = super
      end

      # One side as read: its scope, the passages and words read, whether
      # that is the whole side, and the whole side's passages and words
      # (WordScope::Count); +copies+ WordScope#copies_note.
      Side = Data.define(:scope, :passages_read, :words_read, :whole, :passages, :size, :copies)

      Result = Data.define(:status, :a, :b, :measure, :min, :seed, :rows, :candidates, :seconds)

      def initialize(side_sample: SIDE_SAMPLE)
        @side_sample = side_sample
      end

      def run(target:, reference:, measure: DEFAULT_MEASURE, min: DEFAULT_MIN, limit: DEFAULT_LIMIT, seed: DEFAULT_SEED)
        started = clock
        measure = measure.to_s.downcase.delete("-_ ")
        unless Association::KEYNESS_MEASURES.include?(measure)
          raise Nabu::Error, "unknown measure #{measure.inspect} (choose #{Association::KEYNESS_MEASURES.join(', ')})"
        end

        (a, freq_a, streams_a), (b, freq_b) = [target, reference].map { |scope| read(scope, seed) }
        head = { a: a, b: b, measure: measure, min: min, seed: seed }
        hollow = [a, b].find { |side| side.words_read.zero? }
        return Result.new(status: :empty, rows: [], candidates: 0, seconds: clock - started, **head) if hollow

        rows = score(freq_a, freq_b, a.words_read, b.words_read, min, measure)
        shown = rows.first(limit)
        spelled = target.spellings(shown.map(&:word), streams_a)
        shown = shown.map { |row| row.with(word: spelled.fetch(row.word, row.word), token: row.word) }
        Result.new(status: :ok, rows: shown, candidates: rows.size, seconds: clock - started, **head)
      end

      private

      def read(scope, seed)
        ids = scope.sample(@side_sample, seed: seed)
        frequency = Hash.new(0)
        words = 0
        texts = scope.texts(ids)
        streams = texts.keys.zip(scope.streams(texts.values)).to_h
        streams.each_value do |stream|
          words += stream.size
          stream.each { |token| frequency[token] += 1 }
        end
        passages = scope.passage_count
        whole = ids.size == passages.value
        size = whole ? WordScope::Count.new(value: words, exact: true) : scope.size(sample_ids: ids)
        [Side.new(scope: scope, passages_read: ids.size, words_read: words, whole: whole, passages: passages,
                  size: size, copies: scope.copies_note), frequency, streams]
      end

      def score(freq_a, freq_b, size_a, size_b, min, measure)
        rows = freq_a.filter_map do |word, count_a|
          next if count_a < min

          count_b = freq_b[word]
          next unless count_a * size_b > count_b * size_a

          ll = Association.keyness_log_likelihood(count_a, count_b, size_a, size_b)
          next if measure == "logratio" && ll < SIGNIFICANT

          Row.new(word: word, count_a: count_a, rate_a: Association.per_million(count_a, size_a), count_b: count_b,
                  rate_b: Association.per_million(count_b, size_b), log_likelihood: ll,
                  log_ratio: Association.log_ratio(count_a, count_b, size_a, size_b))
        end
        key = measure == "logratio" ? :log_ratio : :log_likelihood
        rows.sort_by { |row| [-row.public_send(key), row.word] }
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
