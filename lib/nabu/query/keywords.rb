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
    #
    # == What is ranked (the reading rules, every one printed under the list)
    #
    # A keyness list by G² alone is led by function words and by any lemma
    # one lemmatizer spells its own way (measured 2026-12-26 on fourth-century
    # BCE Greek against the second century CE: ἠέ, ὅστις and δέομαι led, the
    # first a Diorisis spelling of ἤ that GLAUx lemmatizes otherwise, and
    # Diorisis holds 58% of the fourth century's words but 20% of the
    # second's). So, as Hardie (2014) recommends, significance and effect
    # size are read together, and the comparison is made like for like:
    #
    # 1. Like for like by lemmatizer. A stratum is the source that asserted
    #    the lemmas (a lemma layer's own source where there is one) and its
    #    grade (gold, checked by hand; silver, automatic). Only strata holding
    #    STRATUM_FLOOR words or more on both sides are compared, and B's rate
    #    of each lemma is re-weighted to A's mix of strata (direct
    #    standardization): rate_B = Σ_s w_s · b_s / N_B,s with w_s = N_A,s / N_A.
    #    A lemma one lemmatizer spells its own way then counts only against
    #    that lemmatizer's own text. Where no stratum is shared (two
    #    languages, two sources) the subcorpora are compared whole, and the
    #    answer says so.
    # 2. An effect-size floor: the log ratio must reach --min-ratio
    #    (default 1, twice as frequent in A).
    # 3. A frequency floor: --min attestations in A (default 5).
    # 4. Closed-class words left out: a one-letter lemma (a letter, a
    #    numeral, a one-letter preposition) by its form; by part of speech
    #    where the library holds one for the language (+word_classes+; for
    #    Latin the LiLa form table). --all-words keeps them.
    # 5. Then ranked by G², computed on A's count against B's re-weighted
    #    count.
    #
    # == Read from the precompiled rollup only
    #
    # Both subcorpora are summed from lemma_rollup (one row per lemma,
    # language, century, basis, stage, grade and source) and their sizes
    # from lemma_denominators: indexed reads of the language's rows, never
    # the passages. A century is the midpoint of the document's date
    # envelope, as on the lemma card; undated documents belong to no
    # century. The unit is the rollup's: one lemma attestation = one
    # distinct lemma in one passage, until the lemma index carries token
    # counts (the next full rebuild); then every running word counts. The
    # answer names its unit. An absent or unbuilt rollup is a +status+.
    class Keywords
      DEFAULT_LIMIT = 20
      # const: the default floor on A's attestations — a reading choice, not a corpus claim
      DEFAULT_MIN = 5
      # const: the default log-ratio floor (twice as frequent in A) — Hardie's (2014) reading convention
      DEFAULT_MIN_RATIO = 1.0
      # const: the words a stratum needs on each side for its rate to be re-weighted — a reading choice
      STRATUM_FLOOR = 10_000
      # const: the zero-count stand-in of the log ratio (Hardie 2014), part of the measure
      ZERO_STANDIN = 0.5
      # const: the index rows read to choose a lemma's shown spelling — a display choice
      SPELLING_SAMPLE = 200
      # const: the index rows read for the spellings of one whole list — a read bound: a list
      # of a thousand rows read 200,000 index rows cold (5 s where the budget is 3)
      SPELLING_READS = 20_000
      # const: the fewest index rows read for one spelling, however long the list
      SPELLING_FLOOR = 20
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

      # How the lists were read: +strata+ the lemmatizing strata compared
      # (nil = compared whole, none shared), +closed+ how many lemmas the
      # closed-class rule left out and +classes+ whether a part of speech
      # was held for the language; +all_words+ the rule switched off.
      Reading = Data.define(:strata, :min_ratio, :closed, :classes, :all_words)

      # +status+ :ok | :absent (no rollup tables) | :unbuilt | :empty (a
      # subcorpus holds no lemmatized words) | :unknown_source.
      # +size_a+/+size_b+ the words compared; +unit+ :tokens or
      # :attestations.
      Result = Data.define(:status, :a, :b, :grades, :size_a, :size_b, :unit, :min, :rows, :candidates,
                           :seconds, :detail, :reading) do
        def initialize(detail: nil, reading: nil, **) = super
      end

      # +word_classes+ answers #held?(language) and #closed?(language, key)
      # (nil: no part of speech held anywhere).
      def initialize(catalog:, fulltext: nil, word_classes: nil, stratum_floor: STRATUM_FLOOR)
        @catalog = catalog
        @fulltext = fulltext
        @word_classes = word_classes
        @stratum_floor = stratum_floor
      end

      # +target+ is subcorpus A, +reference+ subcorpus B (Side each).
      def run(target:, reference:, grade: nil, min: DEFAULT_MIN, min_ratio: DEFAULT_MIN_RATIO, all_words: false,
              limit: DEFAULT_LIMIT)
        started = clock
        grades = grade ? [grade] : GRADES
        state = ->(status, detail = nil) { empty(status, [target, reference], grades, min, started, detail) }
        return state.call(:absent) unless tables?
        return state.call(:unbuilt) if @catalog[Store::LemmaRollup::DENOMINATOR_TABLE].empty?

        unknown = [target.source, reference.source].compact.reject { |slug| source_id(slug) }
        return state.call(:unknown_source, unknown.first) unless unknown.empty?

        sizes = [target, reference].map { |side| sizes(side, grades) }
        hollow = [target, reference].zip(sizes).find { |_, size| size.values.sum { |cell| cell[:words] }.zero? }
        return state.call(:empty, hollow.first.label) if hollow

        counts = [target, reference].map { |side| counts(side, grades) }
        unit = unit_of(sizes, counts)
        frame = frame(sizes, unit)
        rows = score(counts, frame, unit, min, min_ratio)
        shown, closed = keep_open_class(rows, target.language, limit, all_words)
        Result.new(status: :ok, a: target, b: reference, grades: grades, size_a: frame[:size_a],
                   size_b: frame[:size_b], unit: unit, min: min, rows: spell(shown, target),
                   candidates: rows.size, seconds: clock - started,
                   reading: Reading.new(strata: frame[:labels], min_ratio: min_ratio, closed: closed,
                                        classes: @word_classes&.held?(target.language) || false,
                                        all_words: all_words))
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

      # A one-letter lemma: a letter, a numeral, a one-letter preposition —
      # closed class by its form.
      def self.one_letter?(key) = key.scan(/[\p{L}\p{N}]/).size == 1

      # The index rows read to choose one row's spelling in a list of
      # +shown+ rows: the full sample for a page, fewer per row as the list
      # grows, so the whole list stays inside SPELLING_READS.
      def self.spelling_sample(shown)
        return SPELLING_SAMPLE if shown.zero?

        (SPELLING_READS / shown).clamp(SPELLING_FLOOR, SPELLING_SAMPLE)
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

      def layer_column?(table)
        @layer_columns ||= {}
        @layer_columns.fetch(table) do
          @layer_columns[table] = @catalog.schema(table).any? { |column, _| column == :layer_source_id }
        end
      end

      # The source that asserted a cell's lemmas: a layer's own source, else
      # the passage's.
      def asserting(table)
        return :source_id unless layer_column?(table)

        Sequel.function(:coalesce, :layer_source_id, :source_id)
      end

      def tokens_selection
        [Sequel.function(:sum, :tokens).as(:tokens), Sequel.function(:count, :tokens).as(:counted),
         Sequel.function(:count).*.as(:rows)]
      end

      # { [source id, grade] => { words:, tokens:, complete: } } of a subcorpus.
      def sizes(side, grades)
        table = Store::LemmaRollup::DENOMINATOR_TABLE
        selection = [asserting(table).as(:asserted), :grade, Sequel.function(:sum, :attestations).as(:words)]
        selection += tokens_selection if token_column?(table)
        scoped(table, side, grades).group(asserting(table), :grade).select(*selection).to_h do |row|
          complete = token_column?(table) && row[:counted] == row[:rows]
          [[row[:asserted], row[:grade]], { words: row[:words].to_i, tokens: row[:tokens].to_i, complete: complete }]
        end
      end

      # { folded lemma => { [source id, grade] => [attestations, tokens] } },
      # and whether every cell carries its tokens (under :complete).
      def counts(side, grades)
        table = Store::LemmaRollup::LEMMA_TABLE
        selection = [:lemma, asserting(table).as(:asserted), :grade,
                     Sequel.function(:sum, :occurrences).as(:attestations)]
        selection += tokens_selection if token_column?(table)
        complete = token_column?(table)
        out = Hash.new { |hash, key| hash[key] = {} }
        scoped(table, side, grades).group(:lemma, asserting(table), :grade).select(*selection).each do |row|
          complete &&= row[:counted] == row[:rows]
          out[row[:lemma]][[row[:asserted], row[:grade]]] = [row[:attestations].to_i, row[:tokens].to_i]
        end
        { lemmas: out, complete: complete }
      end

      # Tokens only when every cell on both sides carries them.
      def unit_of(sizes, counts)
        sized = sizes.all? { |side| side.each_value.all? { |cell| cell[:complete] } }
        sized && counts.all? { |side| side[:complete] } ? :tokens : :attestations
      end

      # The comparison frame: the shared strata (or the whole subcorpora
      # when none is shared), their sizes on each side, and A's weights.
      def frame(sizes, unit)
        key = unit == :tokens ? :tokens : :words
        side_a, side_b = sizes.map { |side| side.transform_values { |cell| cell[key] } }
        shared = side_a.keys.select { |s| side_a[s] >= @stratum_floor && side_b.fetch(s, 0) >= @stratum_floor }
        return whole_frame(side_a, side_b) if shared.empty?

        size_a = shared.sum { |s| side_a[s] }
        { strata: shared, size_a: size_a, size_b: shared.sum { |s| side_b[s] },
          sizes_b: side_b, weights: shared.to_h { |s| [s, side_a[s].to_f / size_a] }, labels: labels(shared) }
      end

      def whole_frame(side_a, side_b)
        { strata: nil, size_a: side_a.values.sum, size_b: side_b.values.sum, labels: nil }
      end

      def labels(strata)
        slugs = @catalog[:sources].where(id: strata.map(&:first).uniq).as_hash(:id, :slug)
        strata.map { |id, grade| "#{slugs.fetch(id, id)} #{grade}" }.sort
      end

      # The lemmas commoner in A by the effect floor, ranked by G²;
      # punctuation lemmas (no letter or digit — the Indexer's
      # running-word rule) are no words.
      def score(counts, frame, unit, min, min_ratio)
        index = unit == :tokens ? 1 : 0
        lemmas_b = counts.last[:lemmas]
        rows = counts.first[:lemmas].filter_map do |lemma, cells|
          next unless Store::Indexer::WORD_LEMMA.match?(lemma)

          freq_a, freq_b, expected_b = frequencies(cells, lemmas_b.fetch(lemma, {}), frame, index)
          next if freq_a < min

          ratio = self.class.log_ratio(freq_a, expected_b, frame[:size_a], frame[:size_b])
          next if ratio < min_ratio || !ratio.positive?

          Row.new(lemma: lemma, key: lemma, count_a: freq_a, count_b: freq_b,
                  g2: self.class.log_likelihood(freq_a, expected_b, frame[:size_a], frame[:size_b]), log_ratio: ratio)
        end
        rows.sort_by { |row| [-row.g2, row.key] }
      end

      # A's count, B's count and B's count re-weighted to A's mix of
      # strata (B's own count when compared whole).
      def frequencies(cells_a, cells_b, frame, index)
        unless frame[:strata]
          freq_b = cells_b.values.sum { |cell| cell[index] }
          return [cells_a.values.sum { |cell| cell[index] }, freq_b, freq_b]
        end

        strata = frame[:strata]
        freq_a = strata.sum { |s| cells_a.fetch(s, [0, 0])[index] }
        freq_b = strata.sum { |s| cells_b.fetch(s, [0, 0])[index] }
        rate_b = strata.sum { |s| frame[:weights][s] * cells_b.fetch(s, [0, 0])[index] / frame[:sizes_b][s] }
        [freq_a, freq_b, rate_b * frame[:size_b]]
      end

      # The rows to show, past the closed-class rule; [rows, lemmas left out]
      # (counted over the rows read to fill the list).
      def keep_open_class(rows, language, limit, all_words)
        return [rows.first(limit), 0] if all_words

        shown = []
        closed = 0
        rows.each do |row|
          break if shown.size >= limit

          if self.class.one_letter?(row.key) || @word_classes&.closed?(language, row.key)
            closed += 1
          else
            shown << row
          end
        end
        [shown, closed]
      end

      # A shown row carries an indexed spelling of its lemma where the
      # lemma index is at hand (the rollup keeps the folded key only): the
      # commonest among its first index rows, so δῆλος is not shown as the
      # island Δῆλος that folds the same.
      def spell(rows, side)
        return rows unless @fulltext&.table_exists?(Store::Indexer::LEMMA_TABLE)

        languages = LanguageAliases.variants(side.language)
        sample = self.class.spelling_sample(rows.size)
        rows.map do |row|
          raw = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: row.key, language: languages)
                                                      .limit(sample).select_map(:lemma_raw)
                                                      .tally.max_by { |spelling, count| [count, spelling] }&.first
          raw ? row.with(lemma: Nabu::Normalize.nfc(raw)) : row
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
