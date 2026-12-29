# frozen_string_literal: true

require_relative "../../query/word_scope"
require_relative "../../query/word_collocates"
require_relative "../../query/association"

# Nabu::CLI — `nabu collocates --words` (word forms in a window) and the
# word scope the word commands share. A partial of lib/nabu/cli/query.rb,
# loaded by lib/nabu/cli/query/collocates.rb.
module Nabu
  class CLI < Thor
    no_commands do
      # Word forms: asked for, or an option only word forms take.
      def collocates_words?
        return true if options[:words] || options[:source] || options[:exact] || options[:seed]
        return true if options[:from] || options[:to] || options[:century]
        return true if %w[ll mi].include?(options[:measure])

        Nabu::Query::TierScope::TIERS.include?(options[:tier])
      end

      # [left, right] of a lemma window, or [nil, nil] (the passage).
      def collocate_sides(default = nil)
        both = options[:window]&.to_i || default
        left = options[:left]&.to_i || both
        right = options[:right]&.to_i || both
        return [nil, nil] if left.nil? && right.nil?

        [left || 0, right || 0].tap do |sides|
          raise Thor::Error, "collocates: a window is 0 words or more" if sides.any?(&:negative?)
        end
      end

      def collocate_window_words(result)
        left = result.left
        right = result.right
        return "#{pluralize(left, 'word')} either side" if left == right

        "#{pluralize(left, 'word')} before and #{pluralize(right, 'word')} after"
      end

      def collocates_fallback_line(name, lemma)
        "no #{name} passage carries the lemma #{lemma}: read as word forms (the text as search folds it)"
      end

      # The word scope of the current options (Query::WordScope).
      def options_word_scope(catalog, fulltext, registry, lang:, source: options[:source], document: nil)
        from, to = date_window
        tier = document ? nil : lane_tier_scope(catalog, registry)
        Nabu::Query::WordScope.new(catalog: catalog, fulltext: fulltext, lang: lang, source: source,
                                   document: document, from: from, to: to, tier_scope: tier)
      rescue Nabu::Error => e
        raise Thor::Error, e.message
      end

      def collocate_words(word, line)
        config = Nabu::Config.load
        catalog = open_catalog(config)
        fulltext = open_fulltext(config)
        raise Thor::Error, "collocates: no index — run nabu sync or nabu rebuild" unless catalog && fulltext

        registry = Nabu::TierList.load(config.sources_path)
        language = options[:lang].to_s.strip
        scope = options_word_scope(catalog, fulltext, registry, lang: language.empty? ? nil : language)
        left, right = collocate_sides(Nabu::Query::WordCollocates::DEFAULT_WINDOW)
        result = Nabu::Query::WordCollocates.new(scope: scope).run(
          word, left: left, right: right, min: options[:min].to_i, limit: options[:limit].to_i,
                measure: options[:measure] || Nabu::Query::WordCollocates::DEFAULT_MEASURE,
                seed: (options[:seed] || Nabu::Query::WordCollocates::DEFAULT_SEED).to_i, exact: options[:exact]
        )
        say line if line
        names = if language.empty?
                  {}
                else
                  { language => collocates_language(catalog,
                                                    language).delete_suffix(" (#{language})") }
                end
        print_word_collocates(result, scope.label(names))
      rescue Nabu::Error => e
        raise Thor::Error, "collocates: #{e.message}"
      ensure
        scope&.close
        catalog&.disconnect
        fulltext&.disconnect
      end

      def print_word_collocates(result, label)
        window = "within #{collocate_window_words(result)}"
        case result.status
        when :not_a_word then return say("collocates: #{result.word} is not one word of the index")
        when :unattested then return say("collocates of #{result.word}: no passage of #{label} holds it")
        when :out_of_time
          return say("collocates of #{result.word} in #{label}: the #{result.budget} s time limit ran out before " \
                     "its passages were counted — name a source (--source SLUG) or a date window to narrow the scope")
        end

        say "collocates of #{result.word} in #{label} — word forms, #{window}, ranked by " \
            "#{Nabu::Query::Association::NAMES.fetch(result.measure)}"
        say "  #{result.word} (#{result.term} as the index folds it) stands #{commafy(result.node_count.value)} " \
            "#{word_mark(result.node_count)}times in #{'≈' unless result.node_passages_exact}" \
            "#{commafy(result.node_passages)} passages; the scope holds " \
            "#{commafy(result.scope_passages.value)} passages and #{word_mark(result.size)}" \
            "#{commafy(result.size.value)} words#{' (estimated from a sample)' unless result.size.exact}"
        say "  #{word_read_line(result)}"
        say "  #{word_totals_line(result)}"
        say "  #{word_partial_line(result)}" if result.partial?
        say "  copies: #{result.copies}"
        return say("  no collocate stands within the window #{result.min} times or more") if result.rows.empty?

        say ""
        print_word_collocate_table(result)
        say ""
        say "  check: #{word_check(result)}"
        say "  #{result.rows.size} shown of #{commafy(result.candidates)} collocates seen #{result.min} times or " \
            "more · #{result.seconds.round(1)}s"
      end

      def word_mark(count) = count.exact ? "" : "≈"

      def word_read_line(result)
        return "every one of its passages read" unless result.sampled?
        if result.node_from_sample
          return "its lines are the #{commafy(result.read_passages)} passages holding it in the scope sample " \
                 "(seed #{result.seed}); together is scaled to all its passages"
        end

        "a seeded sample of #{commafy(result.read_passages)} of its passages read (seed #{result.seed}; at most " \
          "#{commafy(result.cap)} passages or " \
          "#{commafy(Nabu::Query::WordCollocates::CHAR_BUDGET)} characters) — together is scaled to all of them"
      end

      # What the time budget cut short, said plainly.
      def word_partial_line(result)
        said = { scope_sample: "fewer scope passages drawn for the totals than asked",
                 node_lines: "fewer of its passages read than the cap allows",
                 exact: "some shown totals left estimated (their exact count did not finish in time)" }
        parts = result.partial.map { |part| said.fetch(part) }.join("; ")
        "partial, within the #{result.budget} s time budget: #{parts}; the answer stands on what was read"
      end

      def word_totals_line(result)
        return "every total counted exactly (the scope read whole)" if result.estimated.zero? && !options[:exact]
        return "the shown rows' totals counted exactly (--exact)" if result.estimated.zero?

        sample = "estimated from a seeded sample of #{commafy(result.sample_passages)} passages of the scope " \
                 "(seed #{result.seed}), marked ≈"
        return "totals #{sample}; the exact count ran out of time for #{result.estimated} rows" if result.exact_cut

        "totals #{sample} — --exact counts the shown rows"
      end

      def word_check(result)
        top = result.rows.first.word
        gap = [[result.left, result.right].max - 1, 0].max
        scope = word_check_scope
        "nabu search #{result.term} --near #{top} --window #{gap}#{scope} --count counts the passages in the " \
          "\"passages\" column; nabu search #{top}#{scope} --count those holding #{top} (search counts every copy)"
      end

      def word_check_scope
        %i[lang source tier from to century].filter_map do |key|
          if options[key] && !(key == :tier && !Nabu::Query::TierScope::TIERS.include?(options[key]))
            " --#{key} #{options[key]}"
          end
        end.join
      end

      def print_word_collocate_table(result)
        width = [result.rows.map { |row| Nabu::Display.width(row.word) }.max, 4].max
        name = { "logdice" => "logDice", "ll" => "G²", "mi" => "MI" }.fetch(result.measure)
        say "    #{Nabu::Display.ljust('word', width)}  #{'together'.rjust(9)}  #{'passages'.rjust(9)}  " \
            "#{'its total'.rjust(11)}  #{name.rjust(8)}"
        result.rows.each do |row|
          total = "#{'≈' unless row.total_exact}#{commafy(row.total)}"
          say "    #{Nabu::Display.ljust(row.word, width)}  #{commafy(row.together).rjust(9)}  " \
              "#{commafy(row.passages).rjust(9)}  #{total.rjust(11)}  #{format('%.2f', row.score).rjust(8)}"
        end
      end
    end
  end
end
