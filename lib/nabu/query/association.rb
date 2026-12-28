# frozen_string_literal: true

module Nabu
  module Query
    # The association and keyness measures of the word commands
    # (`collocates`, `keywords`), as plain functions of the counts, so each
    # is tested against a hand computation.
    #
    # Collocation, for a node x and a collocate y in a scope of n running
    # words: f_x the node's occurrences, f_y the collocate's, f_xy the
    # times y stands inside the window around an occurrence of x.
    #
    # - logDice (Rychlý 2008, "A lexicographer-friendly association
    #   score", RASLAN 2008, pp. 6–9): 14 + log2(2·f_xy / (f_x + f_y)).
    #   At most 14; independent of n.
    # - log-likelihood G² (Dunning 1993, "Accurate methods for the
    #   statistics of surprise and coincidence", Computational
    #   Linguistics 19(1):61–74) on the 2×2 table O11 = f_xy,
    #   O12 = f_x − f_xy, O21 = f_y − f_xy, O22 = n − f_x − f_y + f_xy,
    #   each E = row total × column total / n: G² = 2·Σ O·ln(O/E), a zero
    #   cell's term dropped. Signed: negative when f_xy is below its
    #   expectation f_x·f_y/n (the pair repels).
    # - pointwise mutual information (Church & Hanks 1990, "Word
    #   association norms, mutual information, and lexicography",
    #   Computational Linguistics 16(1):22–29): log2(f_xy·n / (f_x·f_y)).
    #
    # Keyness, for a word with counts a and b in subcorpora of c and d
    # words: G² in its two-cell form (Dunning 1993, as Rayson & Garside
    # 2000 apply it) and the log ratio (Hardie 2014, "Log Ratio — an
    # informal introduction", CASS, Lancaster University):
    # log2((a/c) / (b/d)), a zero count taken as 0.5.
    module Association
      # const: logDice's additive constant (Rychlý 2008), part of the measure
      LOG_DICE_BASE = 14
      # const: the zero-count stand-in of the log ratio (Hardie 2014), part of the measure
      ZERO_STANDIN = 0.5

      # const: the collocation measures a reader names — code, not corpus
      COLLOCATION_MEASURES = %w[logdice ll mi].freeze
      # const: the keyness measures a reader names — code, not corpus
      KEYNESS_MEASURES = %w[ll logratio].freeze

      # How each measure is named to a reader, in words.
      NAMES = {
        "logdice" => "logDice (Rychlý 2008): 14 + log2(2·f_xy / (f_x + f_y)), at most 14, " \
                     "each point less halves the share the two have in common",
        "ll" => "log-likelihood G² (Dunning 1993): how sure the difference from chance is — " \
                "3.84 is p < 0.05, 10.83 p < 0.001, 15.13 p < 0.0001",
        "mi" => "mutual information (Church & Hanks 1990): log2(f_xy·n / (f_x·f_y)), " \
                "how many times likelier than chance, in powers of two",
        "logratio" => "log ratio (Hardie 2014): log2 of A's rate over B's — 1 is twice as frequent in A, " \
                      "3 eight times"
      }.freeze

      module_function

      def log_dice(f_xy, f_x, f_y)
        return -Float::INFINITY unless f_xy.positive?

        LOG_DICE_BASE + Math.log2(2.0 * f_xy / (f_x + f_y))
      end

      def mutual_information(f_xy, f_x, f_y, words)
        return -Float::INFINITY unless f_xy.positive? && f_x.positive? && f_y.positive?

        Math.log2(f_xy.to_f * words / (f_x.to_f * f_y))
      end

      # Signed G² of the 2×2 collocation table (module note).
      def collocation_log_likelihood(f_xy, f_x, f_y, words)
        n = words
        f_xy = [f_xy, f_x, f_y].min
        cells = [[f_xy, f_x, f_y], [f_x - f_xy, f_x, n - f_y], [f_y - f_xy, n - f_x, f_y],
                 [n - f_x - f_y + f_xy, n - f_x, n - f_y]]
        sum = cells.sum do |observed, row, column|
          next 0.0 unless observed.positive?

          observed * Math.log(observed.to_f * n / (row.to_f * column))
        end
        g2 = 2 * sum
        f_xy.to_f * n < f_x.to_f * f_y ? -g2 : g2
      end

      # The collocation score under +measure+ (a COLLOCATION_MEASURES name).
      def collocation(measure, f_xy:, f_x:, f_y:, words:)
        case measure
        when "logdice" then log_dice(f_xy, f_x, f_y)
        when "ll" then collocation_log_likelihood(f_xy, f_x, f_y, words)
        when "mi" then mutual_information(f_xy, f_x, f_y, words)
        else raise Nabu::Error, "unknown measure #{measure.inspect} (choose #{COLLOCATION_MEASURES.join(', ')})"
        end
      end

      # Two-cell keyness G² (module note): +a+/+b+ the word's counts,
      # +c+/+d+ the subcorpora's sizes.
      def keyness_log_likelihood(freq_a, freq_b, size_a, size_b)
        expected = (freq_a + freq_b).to_f / (size_a + size_b)
        sum = 0.0
        sum += freq_a * Math.log(freq_a / (size_a * expected)) if freq_a.positive?
        sum += freq_b * Math.log(freq_b / (size_b * expected)) if freq_b.positive?
        2 * sum
      end

      def log_ratio(freq_a, freq_b, size_a, size_b)
        freq_a = ZERO_STANDIN if freq_a.zero?
        freq_b = ZERO_STANDIN if freq_b.zero?
        Math.log2((freq_a.to_f / size_a) / (freq_b.to_f / size_b))
      end

      # Occurrences per million words.
      def per_million(count, size) = size.positive? ? count * 1_000_000.0 / size : 0.0
    end
  end
end
