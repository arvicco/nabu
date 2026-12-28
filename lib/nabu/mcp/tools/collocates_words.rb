# frozen_string_literal: true

require_relative "../../query/word_scope"
require_relative "../../query/word_collocates"
require_relative "../../query/association"
require_relative "../../timeline"

# Nabu::MCP::Tools — nabu_collocates over word forms and in a window of
# lemmas (the `nabu collocates --words` and `--window` answers). A partial
# of lib/nabu/mcp/tools.rb, loaded after tools/collocates.rb.
module Nabu
  module MCP
    class Tools
      # The arguments only the word-form lane takes.
      COLLOCATES_WORD_ARGS = %w[words source from to century exact seed].freeze

      private

      # Word forms: asked for, or an argument only word forms take (the
      # command line's rule, CLI#collocates_words?).
      def collocates_words?(args)
        return true if COLLOCATES_WORD_ARGS.any? { |key| args.key?(key) && args[key] != false }
        return true if %w[ll mi].include?(args["measure"])

        Query::TierScope::TIERS.include?(args["tier"])
      end

      # [left, right] of a window, or [nil, nil] (the passage); +default+
      # the width either side when none is named.
      def collocate_window(args, default = nil)
        both = int_arg(args, "window") || default
        left = int_arg(args, "left") || both
        right = int_arg(args, "right") || both
        return [nil, nil] if left.nil? && right.nil?

        sides = [left || 0, right || 0]
        raise InvalidArguments, "a window is 0 words or more" if sides.any?(&:negative?)

        sides
      end

      def collocate_years(args)
        century = int_arg(args, "century")
        return [int_arg(args, "from"), int_arg(args, "to")] unless century
        raise InvalidArguments, "century is shorthand for from/to — name one or the other" if args["from"] || args["to"]
        raise InvalidArguments, "there is no century 0 (1 is the 1st c. CE, -1 the 1st c. BCE)" if century.zero?

        Nabu::Timeline.century_bounds(century)
      end

      # nabu_collocates over word forms: Query::WordCollocates.
      def collocate_words(args, head, catalog, fulltext, limit, fallback: nil)
        measure = (string_arg(args, "measure") || Query::WordCollocates::DEFAULT_MEASURE).downcase
        unless Query::Association::COLLOCATION_MEASURES.include?(measure)
          raise InvalidArguments, "measure is one of #{Query::Association::COLLOCATION_MEASURES.join(', ')}"
        end

        left, right = collocate_window(args, Query::WordCollocates::DEFAULT_WINDOW)
        source = string_arg(args, "source")
        from, to = collocate_years(args)
        scope = Query::WordScope.new(catalog: catalog, fulltext: fulltext, lang: head[:language], source: source,
                                     from: from, to: to,
                                     tier_scope: lane_tier_scope(args, source, catalog))
        result = Query::WordCollocates.new(scope: scope).run(
          head[:lemma], left: left, right: right, limit: limit, measure: measure,
                        min: clamp(args["min"], default: Query::WordCollocates::DEFAULT_MIN, max: Float::INFINITY),
                        seed: int_arg(args, "seed") || Query::WordCollocates::DEFAULT_SEED, exact: args["exact"] == true
        )
        json(word_collocates_payload(result, head.merge(scope: scope.label), fallback))
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      ensure
        scope&.close
      end

      def word_collocates_payload(result, head, fallback)
        record = { type: "collocates", word: head[:lemma], language: head[:language],
                   language_name: head[:language_name], scope: head[:scope], unit: "word forms",
                   status: result.status.to_s, window: { left: result.left, right: result.right },
                   measure: Query::Association::NAMES.fetch(result.measure), budget_seconds: result.budget }
        record[:note] = fallback if fallback
        return record unless result.status == :ok

        record.merge(word_collocates_counts(result)).merge(
          rows: result.rows.map do |row|
            { word: row.word, together: row.together, passages: row.passages, total: row.total,
              total_exact: row.total_exact, score: row.score.round(2), token: row.token }
          end
        )
      end

      def word_collocates_counts(result)
        {
          folded: result.term, occurrences: result.node_count.value, occurrences_exact: result.node_count.exact,
          node_passages: result.node_passages, node_passages_exact: result.node_passages_exact,
          read_passages: result.read_passages, sampled: result.sampled?,
          seed: result.seed, cap: result.cap, scope_passages: result.scope_passages.value,
          scope_words: result.size.value, scope_words_exact: result.size.exact,
          totals_sample_passages: result.sample_passages, estimated_totals: result.estimated, min: result.min,
          partial: result.partial.map(&:to_s),
          copies: result.copies
        }
      end
    end
  end
end
