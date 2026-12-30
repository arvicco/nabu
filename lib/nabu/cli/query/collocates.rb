# frozen_string_literal: true

require_relative "../../query/collocates"
require_relative "../../query/word_collocates"
require_relative "collocates_words"
require_relative "../../query/record_labels"
require_relative "../../lects"
require_relative "../../mcp/equivalent_command"
require_relative "../tool_json"

# Nabu::CLI — `nabu collocates` (a lemma's company, ranked by logDice).
# A partial of lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    desc "collocates LEMMA --lang CODE", "The lemmas that keep company with a lemma, ranked by logDice"
    long_desc <<~HELP, wrap: false
      The strongest collocates of a lemma: the lemmas found together with it
      more often than their own frequency would lead you to expect, ranked
      by logDice (Rychlý 2008): 14 + log2(2·f_xy / (f_x + f_y)), where f_x
      is the number of passages carrying the lemma you asked for, f_y those
      carrying the collocate and f_xy those carrying both. 14 is the
      ceiling (the two always appear together); every point less halves
      the share they have in common. The score does not grow with the size
      of the library, so scores can be compared between lemmas.

      TOGETHER MEANS THE SAME PASSAGE. Co-occurrence is read from the lemma
      index, which knows which lemmas a passage holds, not where they stand
      in it: two lemmas are together when one passage (a verse, a sentence
      or a section, as the source cuts its text) carries both. That is
      wider than the window of five words either side that most corpus
      tools use, so function words rank high; --min raises the floor. A
      passage carrying more than #{Nabu::Query::Collocates::LONG_PASSAGE} lemmas (a chapter or a page, as some
      sources cut their text) holds every frequent word of the language,
      so it is left out of "together" and of the lemma's own count; the
      collocate's count stays its passages in the whole language. The
      answer says how many of the passages read were left out.

      Each row gives the passages read that hold both ("together"), the
      collocate's own passages in the language, and the score. Every lemma
      FORM folds like `search --lemma`. Gold (checked by hand) and silver
      (automatic) lemmas are read together unless --tier names one.

      A COMMON LEMMA IS SAMPLED. Past #{Nabu::Query::Collocates::READ_CEILING} passages the command reads an evenly
      spread sample of the lemma's passages (every k-th, so every source is
      drawn from), counts "together" in those, and scales the count to all
      of them for the score; the answer says how many it read. This keeps
      the command inside a few seconds for λόγος (74,000 Greek passages).

      OPENING THE LINES. --with LEMMA lists the passages that hold both
      lemmas, with the exact number: open any row of the ranking with it.
      Read with `nabu show URN`.

      A WINDOW OF WORDS. --window N (or --left N / --right N) counts a
      collocate only within N words of the lemma, read from the passages'
      lemma annotations (the first #{Nabu::Query::Collocates::WINDOW_CEILING} passages, evenly spread, when
      there are more): still once per passage, so the counts keep their
      unit.

      WORD FORMS. --words reads the words of the text itself, as the search
      index folds them, in a window of #{Nabu::Query::WordCollocates::DEFAULT_WINDOW} words either side by default:
      f_x the word's occurrences, f_y each collocate's, f_xy the times it
      stands in the window — with --measure logdice, ll (log-likelihood,
      Dunning 1993) or mi (mutual information, Church & Hanks 1990). A
      language whose texts carry no lemma for the word is read so
      automatically, and the answer says so; --source, --from/--to/--century
      and --tier core|print|all narrow the words read. Each collocate's
      total is estimated from a seeded sample of the scope (marked ≈);
      --exact counts the shown rows' totals exactly within a time budget.

      Examples:
        nabu collocates λόγος --lang grc
        nabu collocates γλαυκῶπις --lang grc --window 2
        nabu collocates hostis --lang lat --words --measure ll
        nabu collocates λόγος --lang grc --with θεός
        nabu collocates hostis --lang lat --tier gold --min 3
    HELP
    option :lang, type: :string, banner: "CODE", desc: "The language (required): grc, lat…"
    option :tier, type: :string, banner: "gold|silver", desc: "Read one lemma tier only (default: both)"
    option :min, type: :numeric, default: Nabu::Query::Collocates::DEFAULT_MIN,
                 desc: "Leave out collocates in fewer passages together (in the passages read)"
    option :limit, type: :numeric, default: Nabu::Query::Collocates::DEFAULT_LIMIT, desc: "Rows shown"
    option :with, type: :string, banner: "LEMMA", desc: "List the passages holding both lemmas"
    option :window, type: :numeric, banner: "N", desc: "Count a collocate only within N words either side"
    option :left, type: :numeric, banner: "N", desc: "Words before the node in the window"
    option :right, type: :numeric, banner: "N", desc: "Words after the node in the window"
    option :words, type: :boolean, default: false, desc: "Read word forms (the text as search folds it), not lemmas"
    option :measure, type: :string, enum: Nabu::Query::Association::COLLOCATION_MEASURES,
                     desc: "With word forms: logdice (default), ll (log-likelihood) or mi"
    option :source, type: :string, banner: "SLUG", desc: "With word forms: read one source"
    option :from, type: :numeric, banner: "YEAR", desc: "With word forms: earliest date (signed year)"
    option :to, type: :numeric, banner: "YEAR", desc: "With word forms: latest date (signed year)"
    option :century, type: :numeric, banner: "N", desc: "With word forms: one century (6, -2)"
    option :exact, type: :boolean, default: false, desc: "With word forms: count the shown rows' totals exactly"
    option :seed, type: :numeric, banner: "N", desc: "With word forms: the sample's seed"
    option :json, type: :boolean, default: false, desc: Nabu::CLI::ToolJson::OPTION_HELP
    def collocates(lemma)
      return print_tool_json("collocates", lemma) if options[:json]

      language = options[:lang].to_s.strip
      if language.empty? && !(options[:words] && options[:source])
        raise Thor::Error, "collocates: name the language with --lang (grc, lat…)"
      end
      return collocate_words(lemma, nil) if collocates_words?

      tier = collocates_tier
      config = Nabu::Config.load
      catalog = open_catalog(config)
      fulltext = open_fulltext(config)
      raise Thor::Error, "collocates: no index — run nabu sync or nabu rebuild" unless catalog && fulltext

      query = Nabu::Query::Collocates.new(catalog: catalog, fulltext: fulltext)
      name = collocates_language(catalog, language)
      if options[:with]
        print_collocate_lines(query.lines(lemma, with: options[:with], language: language, tier: tier,
                                                 limit: options[:limit].to_i), name)
      else
        left, right = collocate_sides
        result = query.run(lemma, language: language, tier: tier, min: options[:min].to_i,
                                  limit: options[:limit].to_i, left: left, right: right)
        return collocate_words(lemma, collocates_fallback_line(name, lemma)) if result.status == :unattested

        print_collocates(result, name)
      end
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    COLLOCATE_STATES = {
      no_index: "no lemma index (the fulltext index predates lemma search) — run nabu sync or nabu rebuild",
      no_frequencies: "the lemma index predates its frequency table, which the score needs — " \
                      "the next nabu rebuild builds it"
    }.freeze

    no_commands do
      def collocates_tier
        tier = options[:tier]
        return nil if tier.nil? || Nabu::Query::TierScope::TIERS.include?(tier)
        return tier if Nabu::Query::Collocates::TIERS.include?(tier)

        raise Thor::Error, "collocates: --tier is gold or silver (lemmas) or core, print or all (word forms)"
      end

      # "Ancient Greek (grc)" — the language named, its code beside.
      def collocates_language(catalog, code)
        name = Nabu::Query::RecordLabels.new(catalog: catalog, lects: Nabu::Lects.load_default).language_name(code)
        name ? "#{name} (#{code})" : code
      rescue Nabu::Error
        code
      end

      def print_collocates(result, name)
        state = COLLOCATE_STATES[result.status]
        raise Thor::Error, "collocates: #{state}" if state
        if result.status == :unattested
          return say("collocates of #{result.node}: no #{name} passage carries this lemma")
        end

        say "collocates of #{result.node} in #{name} — #{result.tiers.join(' + ')} lemmas, ranked by logDice"
        if result.window?
          say "  together = within #{collocate_window_words(result)} of it in the same passage (the passage's " \
              "lemma annotation, punctuation not counted), once per passage"
        else
          say "  together = in the same passage (a verse, sentence or section as the source cuts it), " \
              "not a window of words; a passage of more than #{result.long_passage} lemmas (a chapter, a page) " \
              "is left out#{collocates_left_out_note(result)}"
        end
        say "  #{result.node} stands in #{commafy(result.node_passages)} passages#{collocates_sample_note(result)}"
        if result.rows.empty?
          return say("  no collocate stands together with it in #{pluralize(result.min, 'passage')} or more")
        end

        say ""
        print_collocate_table(result)
        say ""
        quote = ->(word) { Nabu::MCP::EquivalentCommand.quote(word) }
        say "  open the lines of any row with --with LEMMA: nabu collocates #{quote.call(result.node)} " \
            "--lang #{result.language} --with #{quote.call(result.rows.first.lemma)}"
        say "  #{pluralize(result.rows.size, 'collocate')} shown (together in #{pluralize(result.min, 'passage')} " \
            "or more) · #{result.seconds.round(1)}s"
      end

      def collocates_left_out_note(result)
        return "" if result.left_out.zero?

        " — #{commafy(result.left_out)} of the passages read"
      end

      def collocates_sample_note(result)
        return "; all of them read" unless result.sampled?

        "; an evenly spread #{commafy(result.read_passages)} of them read — \"together\" counts those, " \
          "the score scales it to all #{commafy(result.node_passages)}"
      end

      def print_collocate_table(result)
        width = [result.rows.map { |row| Nabu::Display.width(row.lemma) }.max, 5].max
        say "    #{Nabu::Display.ljust('lemma', width)}  #{'together'.rjust(9)}  #{'its passages'.rjust(12)}  logDice"
        result.rows.each do |row|
          say "    #{Nabu::Display.ljust(row.lemma, width)}  #{commafy(row.together).rjust(9)}  " \
              "#{commafy(row.frequency).rjust(12)}  #{format('%.2f', row.log_dice).rjust(7)}"
        end
      end

      def print_collocate_lines(lines, name)
        raise Thor::Error, "collocates: #{COLLOCATE_STATES.fetch(lines.status)}" if lines.status == :no_index
        return say("#{lines.node}: no #{name} passage carries this lemma") if lines.status == :unattested

        say "#{lines.node} with #{lines.partner} in #{name}: #{commafy(lines.total)} " \
            "#{lines.total == 1 ? 'passage holds' : 'passages hold'} both" \
            "#{" (the first #{lines.lines.size} shown)" if lines.lines.size < lines.total}"
        lines.lines.each do |line|
          say "  #{line.urn} [#{line.language}] (#{line.source})"
          say "    #{truncate_line(line.text, 160)}"
        end
      end
    end
  end
end
