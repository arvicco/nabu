# frozen_string_literal: true

require_relative "association"
require_relative "word_scope"
require_relative "language_aliases"
require_relative "../store/lemma_rollup"
require_relative "../store/indexer"

module Nabu
  module Query
    # `nabu freq`: the commonest words — or lemmas — of a language, a
    # source or a document, with their counts and rates per million.
    #
    # == Word forms (Query::WordScope)
    #
    # Counted in the full-text index's own tokens. A scope of SAMPLE
    # passages or fewer is read whole and every count is exact. A larger one
    # is read through a uniform sample of SAMPLE passages drawn with the
    # seed: the counts are the sample's and the rate per million is read
    # off the sample's own words — an estimate, and the answer says so with
    # the sample's size, the seed and the whole scope's size. No prepared
    # table holds a word list per language (WordKeywords' class note).
    #
    # == Lemmas (the prepared lemma rollup)
    #
    # Summed from lemma_rollup (one row per lemma, language, century, basis,
    # stage, grade and source) and divided by lemma_denominators — exact,
    # and in the rollup's own unit: running words where every row carries
    # them, else attestations (one lemma in one passage), said so. A
    # century is the midpoint of the document's date envelope, as on the
    # lemma card.
    class WordFreq
      DEFAULT_LIMIT = 30
      # const: passages read before a seeded sample stands for the scope — sized to the reader budget
      SAMPLE = 4_000
      # const: the seed a sample uses when none is named — any fixed number, so a run repeats
      DEFAULT_SEED = 1
      # const: the grades a lemma list counts — the rollup holds no other
      GRADES = %w[gold silver].freeze

      Row = Data.define(:word, :count, :per_million)

      # +read_passages+/+read_words+: what was counted; +whole+: the whole
      # scope; +passages+/+size+: the whole scope (WordScope::Count; nil for
      # lemmas); +unit+ :tokens | :attestations; +distinct+ the different
      # words (or lemmas) counted.
      Result = Data.define(:status, :mode, :label, :rows, :distinct, :read_passages, :read_words, :whole,
                           :passages, :size, :unit, :seed, :seconds)

      def initialize(sample: SAMPLE)
        @sample = sample
      end

      # Word forms of +scope+ (a WordScope).
      def words(scope, limit: DEFAULT_LIMIT, seed: DEFAULT_SEED)
        started = clock
        ids = scope.sample(@sample, seed: seed)
        frequency = Hash.new(0)
        total = 0
        scope.streams(scope.texts(ids).values).each do |stream|
          total += stream.size
          stream.each { |token| frequency[token] += 1 }
        end
        passages = scope.passage_count
        whole = ids.size == passages.value
        rows = top(frequency, total, limit)
        Result.new(status: total.zero? ? :empty : :ok, mode: :words, label: scope.label, rows: rows,
                   distinct: frequency.size, read_passages: ids.size, read_words: total, whole: whole,
                   passages: passages, size: whole ? WordScope::Count.new(value: total, exact: true) : scope.size,
                   unit: :tokens, seed: whole ? nil : seed, seconds: clock - started)
      end

      # Lemmas of a language, narrowed by +century+ and +source+ (slug),
      # from the rollup.
      def lemmas(catalog, language:, century: nil, source: nil, grade: nil, limit: DEFAULT_LIMIT)
        started = clock
        label = [language, century && "century #{century}", source].compact.join(" · ")
        head = { mode: :lemmas, label: label, read_passages: nil, whole: true, passages: nil, size: nil, seed: nil }
        unless catalog.table_exists?(Store::LemmaRollup::LEMMA_TABLE)
          return Result.new(status: :absent, rows: [], distinct: 0, read_words: 0, unit: :attestations,
                            seconds: clock - started, **head)
        end

        rollup = scoped(catalog, Store::LemmaRollup::LEMMA_TABLE, language, century, source, grade)
        denominators = scoped(catalog, Store::LemmaRollup::DENOMINATOR_TABLE, language, century, source, grade)
        tokens = tokens?(catalog, rollup, denominators)
        column = tokens ? :tokens : :occurrences
        size = denominators.sum(tokens ? :tokens : :attestations).to_i
        counts = rollup.group(:lemma).select_hash(:lemma, Sequel.function(:sum, column).as(:n))
                       .select { |lemma, _| Store::Indexer::WORD_LEMMA.match?(lemma) }
        Result.new(status: size.zero? ? :empty : :ok, rows: top(counts.transform_values(&:to_i), size, limit),
                   distinct: counts.size, read_words: size, unit: tokens ? :tokens : :attestations,
                   seconds: clock - started, **head)
      end

      private

      def scoped(catalog, table, language, century, source, grade)
        ds = catalog[table].where(language: LanguageAliases.variants(language), grade: grade ? [grade] : GRADES)
        ds = ds.where(century: century) if century
        ds = ds.where(source_id: catalog[:sources].where(slug: source).select(:id)) if source
        ds
      end

      # Running words only when every row on both sides carries them.
      def tokens?(catalog, rollup, denominators)
        [Store::LemmaRollup::LEMMA_TABLE, Store::LemmaRollup::DENOMINATOR_TABLE].all? do |table|
          catalog.schema(table).any? { |name, _| name == :tokens }
        end && rollup.where(tokens: nil).empty? && denominators.where(tokens: nil).empty?
      end

      def top(frequency, total, limit)
        frequency.sort_by { |word, count| [-count, word] }.first(limit).map do |word, count|
          Row.new(word: word, count: count, per_million: Association.per_million(count, total))
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
