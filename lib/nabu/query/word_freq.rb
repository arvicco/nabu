# frozen_string_literal: true

require_relative "association"
require_relative "word_scope"
require_relative "deadline"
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
      # const: seconds a word list may spend drawing and reading its sample — the reader budget (3 s, less startup)
      BUDGET = 1.8
      # const: index rows read to find a lemma's commonest spelling — a speed choice
      SPELLING_SAMPLE = 50
      # const: passages read before a seeded sample stands for the scope — sized to the reader budget
      SAMPLE = 4_000
      # const: the seed a sample uses when none is named — any fixed number, so a run repeats
      DEFAULT_SEED = 1
      # const: the grades a lemma list counts — the rollup holds no other
      GRADES = %w[gold silver].freeze

      # +word+ as written (the commonest spelling of the token in the
      # passages read; a lemma its commonest spelling), +token+ the index
      # token counted (nil for lemmas).
      Row = Data.define(:word, :count, :per_million, :token) do
        def initialize(token: nil, **) = super
      end

      # +read_passages+/+read_words+: what was counted; +whole+: the whole
      # scope; +passages+/+size+: the whole scope (WordScope::Count; nil for
      # lemmas); +unit+ :tokens | :attestations; +distinct+ the different
      # words (or lemmas) counted; +copies+ what the scope leaves out as
      # copies (WordScope#copies_note).
      Result = Data.define(:status, :mode, :label, :rows, :distinct, :read_passages, :read_words, :whole,
                           :passages, :size, :unit, :seed, :seconds, :partial, :copies) do
        def initialize(partial: false, copies: nil, **) = super
      end

      def initialize(sample: SAMPLE)
        @sample = sample
      end

      # Word forms of +scope+ (a WordScope); past +budget+ seconds the
      # sample stands as drawn and read (+partial+ says so).
      def words(scope, limit: DEFAULT_LIMIT, seed: DEFAULT_SEED, budget: BUDGET)
        started = clock
        sample = scope.sample_streams(@sample, seed: seed, deadline: Deadline.new(budget))
        frequency = sample.frequency
        total = frequency.values.sum
        passages = scope.passage_count
        whole = sample.complete? && sample.size == passages.value
        ids = sample.ids
        rows = top(frequency, total, limit)
        spelled = scope.spellings(rows.map(&:word), sample.streams)
        rows = rows.map { |row| row.with(word: spelled.fetch(row.word, row.word), token: row.word) }
        Result.new(status: total.zero? ? :empty : :ok, mode: :words, label: scope.label, rows: rows,
                   copies: scope.copies_note,
                   distinct: frequency.size, read_passages: ids.size, read_words: total, whole: whole,
                   passages: passages, size: whole ? WordScope::Count.new(value: total, exact: true) : scope.size,
                   unit: :tokens, seed: whole ? nil : seed, seconds: clock - started, partial: !sample.complete?)
      end

      # The lemmas of document +urn+: every passage's lemmas in the lemma
      # index, one attestation per lemma per passage (the index's unit),
      # each shown in its commonest written spelling there — exact.
      def document_lemmas(catalog, fulltext, urn:, grade: nil, limit: DEFAULT_LIMIT)
        started = clock
        head = { mode: :lemmas, label: urn, whole: true, passages: nil, size: nil, seed: nil, unit: :attestations }
        document = catalog[:documents].where(urn: urn).get(:id)
        unless document
          return Result.new(status: :missing, rows: [], distinct: 0, read_passages: 0, read_words: 0,
                            seconds: clock - started, **head)
        end

        ids = catalog[:passages].where(document_id: document, withdrawn: false).select_map(:id)
        counts = Hash.new(0)
        spellings = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        ids.each_slice(WordScope::SLICE) do |slice|
          fulltext[Store::Indexer::LEMMA_TABLE].where(passage_id: slice, tier: grade ? [grade] : GRADES)
                                               .select(:lemma_folded, :lemma_raw, :passage_id).distinct
                                               .each do |row|
            key = row[:lemma_folded]
            next unless Store::Indexer::WORD_LEMMA.match?(key)

            counts[key] += 1
            spellings[key][row[:lemma_raw]] += 1
          end
        end
        total = counts.values.sum
        rows = top(counts, total, limit).map do |row|
          spelled = spellings[row.word].max_by { |spelling, count| [count, spelling] }&.first
          spelled ? row.with(word: Nabu::Normalize.nfc(spelled)) : row
        end
        Result.new(status: total.zero? ? :empty : :ok, rows: rows, distinct: counts.size, read_passages: ids.size,
                   read_words: total, seconds: clock - started, **head)
      end

      # Lemmas of a language, narrowed by +century+ and +source+ (slug),
      # from the rollup.
      # +filters+ the tier's source filters (Query::TierScope#filters);
      # +fulltext+, when given, spells each shown lemma as the lemma index
      # writes it most often (the rollup keeps the folded key only).
      def lemmas(catalog, language:, century: nil, source: nil, grade: nil, limit: DEFAULT_LIMIT, filters: {},
                 fulltext: nil)
        started = clock
        label = [language, century && "century #{century}", source].compact.join(" · ")
        head = { mode: :lemmas, label: label, read_passages: nil, whole: true, passages: nil, size: nil, seed: nil }
        unless catalog.table_exists?(Store::LemmaRollup::LEMMA_TABLE)
          return Result.new(status: :absent, rows: [], distinct: 0, read_words: 0, unit: :attestations,
                            seconds: clock - started, **head)
        end

        rollup = scoped(catalog, Store::LemmaRollup::LEMMA_TABLE, language, century, source, grade, filters)
        denominators = scoped(catalog, Store::LemmaRollup::DENOMINATOR_TABLE, language, century, source, grade,
                              filters)
        tokens = tokens?(catalog, rollup, denominators)
        column = tokens ? :tokens : :occurrences
        size = denominators.sum(tokens ? :tokens : :attestations).to_i
        # Ranked and cut in SQL (a language holds a million rollup rows);
        # the rows the word rule drops are made up from a wider cut.
        counts = rollup.group(:lemma).select(:lemma, Sequel.function(:sum, column).as(:n))
                       .order(Sequel.desc(:n), :lemma).limit((limit * 2) + 20)
                       .to_a.map { |row| [row[:lemma], row[:n].to_i] }
                            .select { |lemma, _| Store::Indexer::WORD_LEMMA.match?(lemma) }.to_h
        rows = spell(top(counts, size, limit), fulltext, language)
        Result.new(status: size.zero? ? :empty : :ok, rows: rows,
                   distinct: nil, read_words: size, unit: tokens ? :tokens : :attestations,
                   seconds: clock - started, **head)
      end

      private

      def scoped(catalog, table, language, century, source, grade, filters)
        ds = catalog[table].where(language: LanguageAliases.variants(language), grade: grade ? [grade] : GRADES)
        ds = ds.where(century: century) if century
        ds = ds.where(source_id: catalog[:sources].where(slug: source).select(:id)) if source
        if filters[:exclude_sources]&.any?
          ds = ds.exclude(source_id: catalog[:sources].where(slug: filters[:exclude_sources]).select(:id))
        end
        only = filters[:only_sources]
        ds = ds.where(source_id: catalog[:sources].where(slug: only).select(:id)) if only
        ds
      end

      def spell(rows, fulltext, language)
        return rows unless fulltext&.table_exists?(Store::Indexer::LEMMA_TABLE)

        languages = LanguageAliases.variants(language)
        rows.map do |row|
          raw = fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: row.word, language: languages)
                                                     .limit(SPELLING_SAMPLE).select_map(:lemma_raw)
                                                     .tally.max_by { |spelling, count| [count, spelling] }&.first
          raw ? row.with(word: Nabu::Normalize.nfc(raw)) : row
        end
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
