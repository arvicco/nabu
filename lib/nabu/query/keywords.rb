# frozen_string_literal: true

require_relative "../normalize"
require_relative "../timeline"
require_relative "../store/indexer"
require_relative "../store/lemma_rollup"
require_relative "language_aliases"

module Nabu
  module Query
    # `nabu keywords --lang L [--century N] [--source S] --against …`: the
    # lemmas that mark one subcorpus (A) off from another (B) — keyness.
    # A subcorpus is a language, optionally narrowed to one century and to
    # one source; B is named by --against (a century of the same
    # language), --against-lang and --against-source, which compose.
    #
    # == The measures
    #
    # - Significance: the log-likelihood G² (Dunning 1993; the two-cell form
    #   of Rayson & Garside 2000): with a, b the lemma's counts in A and B
    #   and c, d the subcorpora's sizes, E1 = c(a+b)/(c+d), E2 = d(a+b)/(c+d),
    #   G² = 2(a·ln(a/E1) + b·ln(b/E2)), a zero term dropped. 3.84 is p < 0.05,
    #   10.83 p < 0.001, 15.13 p < 0.0001 at one degree of freedom.
    # - Effect size: the log ratio (Hardie 2014), log2((a/c) / (b/d)); a zero
    #   b is taken as 0.5 so the ratio stays finite. 1 = twice as frequent
    #   in A, 3 = eight times.
    # The list holds the lemmas commoner in A than in B, ranked by G²; a
    # lemma under --min attestations in A is left out.
    #
    # == Read from the precompiled rollup only
    #
    # Both subcorpora are summed from lemma_rollup (one row per lemma,
    # language, century, basis, stage, grade and source) and their sizes
    # from lemma_denominators: two indexed reads of the language's rows,
    # never the passages. A century is the midpoint of the document's date
    # envelope, as on the lemma card; undated documents belong to no
    # century. The unit is the rollup's: one lemma attestation = one
    # distinct lemma in one passage, until the lemma index carries token
    # counts (the next full rebuild); then every running word counts. The
    # answer names its unit. An absent or unbuilt rollup is a +status+.
    class Keywords
      DEFAULT_LIMIT = 20
      # const: the default floor on A's attestations — a reading choice, not a corpus claim
      DEFAULT_MIN = 5
      # const: the zero-count stand-in of the log ratio (Hardie 2014), part of the measure
      ZERO_STANDIN = 0.5
      # const: the grades a reading counts by default — the rollup holds no other
      GRADES = %w[gold silver].freeze

      # A subcorpus: its language (as typed), century (nil = every
      # century, undated included), source slug (nil = every source).
      Side = Data.define(:language, :century, :source) do
        def label
          parts = [language]
          parts << Nabu::Timeline.century_label(century) if century
          parts << source if source
          parts.join(" · ")
        end
      end

      Row = Data.define(:lemma, :key, :count_a, :count_b, :g2, :log_ratio)

      # +status+ :ok | :absent (no rollup tables) | :unbuilt | :empty (a
      # subcorpus holds no lemmatized words) | :unknown_source.
      # +size_a+/+size_b+ the subcorpora's words; +unit+ :tokens or
      # :attestations.
      Result = Data.define(:status, :a, :b, :grades, :size_a, :size_b, :unit, :min, :rows, :candidates,
                           :seconds, :detail) do
        def initialize(detail: nil, **) = super
      end

      def initialize(catalog:, fulltext: nil)
        @catalog = catalog
        @fulltext = fulltext
      end

      # +target+ is subcorpus A, +reference+ subcorpus B (Side each).
      def run(target:, reference:, grade: nil, min: DEFAULT_MIN, limit: DEFAULT_LIMIT)
        started = clock
        grades = grade ? [grade] : GRADES
        state = ->(status, detail = nil) { empty(status, [target, reference], grades, min, started, detail) }
        return state.call(:absent) unless tables?
        return state.call(:unbuilt) if @catalog[Store::LemmaRollup::DENOMINATOR_TABLE].empty?

        unknown = [target.source, reference.source].compact.reject { |slug| source_id(slug) }
        return state.call(:unknown_source, unknown.first) unless unknown.empty?

        sizes = [target, reference].map { |side| size(side, grades) }
        hollow = [target, reference].zip(sizes).find { |_, size| size[:words].zero? }
        return state.call(:empty, hollow.first.label) if hollow

        counts = [target, reference].map { |side| counts(side, grades) }
        unit = unit_of(sizes, counts)
        size_a, size_b = sizes.map { |size| words(size, unit) }
        rows = score(counts, size_a, size_b, unit, min)
        Result.new(status: :ok, a: target, b: reference, grades: grades, size_a: size_a, size_b: size_b, unit: unit,
                   min: min, rows: spell(rows.first(limit), target), candidates: rows.size, seconds: clock - started)
      end

      # G² for one lemma (Rayson & Garside 2000): +freq_a+/+freq_b+ its
      # counts, +size_a+/+size_b+ the subcorpora's sizes.
      def self.log_likelihood(freq_a, freq_b, size_a, size_b)
        total = (freq_a + freq_b).to_f / (size_a + size_b)
        sum = 0.0
        sum += freq_a * Math.log(freq_a / (size_a * total)) if freq_a.positive?
        sum += freq_b * Math.log(freq_b / (size_b * total)) if freq_b.positive?
        2 * sum
      end

      # The log ratio (Hardie 2014), a zero count taken as ZERO_STANDIN.
      def self.log_ratio(freq_a, freq_b, size_a, size_b)
        freq_a = ZERO_STANDIN if freq_a.zero?
        freq_b = ZERO_STANDIN if freq_b.zero?
        Math.log2((freq_a.to_f / size_a) / (freq_b.to_f / size_b))
      end

      private

      def empty(status, sides, grades, min, started, detail)
        Result.new(status: status, a: sides.first, b: sides.last, grades: grades, size_a: 0, size_b: 0,
                   unit: :attestations, min: min, rows: [], candidates: 0, seconds: clock - started, detail: detail)
      end

      def tables?
        @catalog.table_exists?(Store::LemmaRollup::LEMMA_TABLE) &&
          @catalog.table_exists?(Store::LemmaRollup::DENOMINATOR_TABLE)
      end

      def source_id(slug)
        @source_ids ||= {}
        @source_ids[slug] ||= @catalog[:sources].where(slug: slug).get(:id)
      end

      def scoped(table, side, grades)
        ds = @catalog[table].where(language: LanguageAliases.variants(side.language), grade: grades)
        ds = ds.where(century: side.century) if side.century
        ds = ds.where(source_id: source_id(side.source)) if side.source
        ds
      end

      def token_column?(table)
        @token_columns ||= {}
        @token_columns.fetch(table) do
          @token_columns[table] = @catalog.schema(table).any? { |column, _| column == :tokens }
        end
      end

      # The subcorpus's size: attestations, and tokens where every cell has them.
      def size(side, grades)
        table = Store::LemmaRollup::DENOMINATOR_TABLE
        selection = [Sequel.function(:coalesce, Sequel.function(:sum, :attestations), 0).as(:words)]
        selection += tokens_selection if token_column?(table)
        row = scoped(table, side, grades).select(*selection).first
        { words: row[:words].to_i, tokens: row[:tokens], counted: row[:counted], rows: row[:rows] }
      end

      def tokens_selection
        [Sequel.function(:sum, :tokens).as(:tokens), Sequel.function(:count, :tokens).as(:counted),
         Sequel.function(:count).*.as(:rows)]
      end

      # { folded lemma => { attestations:, tokens:, complete: } } of a subcorpus.
      def counts(side, grades)
        table = Store::LemmaRollup::LEMMA_TABLE
        selection = [:lemma, Sequel.function(:sum, :occurrences).as(:attestations)]
        selection += tokens_selection if token_column?(table)
        scoped(table, side, grades).group(:lemma).select(*selection).to_h do |row|
          complete = token_column?(table) && row[:counted] == row[:rows]
          [row[:lemma], { attestations: row[:attestations].to_i, tokens: row[:tokens].to_i, complete: complete }]
        end
      end

      # Tokens only when every cell on both sides carries them.
      def unit_of(sizes, counts)
        sized = sizes.all? { |size| size[:rows] && size[:counted] == size[:rows] }
        counted = counts.all? { |side| side.each_value.all? { |cell| cell[:complete] } }
        sized && counted ? :tokens : :attestations
      end

      def words(size, unit) = unit == :tokens ? size[:tokens].to_i : size[:words]

      # The lemmas commoner in A per word, ranked by G²; punctuation lemmas
      # (no letter or digit — the Indexer's running-word rule) are no words.
      def score(counts, size_a, size_b, unit, min)
        key = unit == :tokens ? :tokens : :attestations
        counts_a, counts_b = counts
        rows = counts_a.filter_map do |lemma, cell|
          freq_a = cell[key]
          freq_b = counts_b.dig(lemma, key).to_i
          next if freq_a < min || freq_a * size_b <= freq_b * size_a || !Store::Indexer::WORD_LEMMA.match?(lemma)

          Row.new(lemma: lemma, key: lemma, count_a: freq_a, count_b: freq_b,
                  g2: self.class.log_likelihood(freq_a, freq_b, size_a, size_b),
                  log_ratio: self.class.log_ratio(freq_a, freq_b, size_a, size_b))
        end
        rows.sort_by { |row| [-row.g2, row.key] }
      end

      # A shown row carries an indexed spelling of its lemma where the
      # lemma index is at hand (the rollup keeps the folded key only).
      def spell(rows, side)
        return rows unless @fulltext&.table_exists?(Store::Indexer::LEMMA_TABLE)

        languages = LanguageAliases.variants(side.language)
        rows.map do |row|
          raw = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: row.key, language: languages)
                                                      .get(:lemma_raw)
          raw ? row.with(lemma: Nabu::Normalize.nfc(raw)) : row
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
