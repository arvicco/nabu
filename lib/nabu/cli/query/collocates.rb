# frozen_string_literal: true

require_relative "../../query/collocates"
require_relative "../../query/record_labels"
require_relative "../../lects"
require_relative "../../mcp/equivalent_command"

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
      tools use, so function words rank high; --min raises the floor.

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

      Examples:
        nabu collocates λόγος --lang grc
        nabu collocates λόγος --lang grc --with θεός
        nabu collocates hostis --lang lat --tier gold --min 3
    HELP
    option :lang, type: :string, banner: "CODE", desc: "The language (required): grc, lat…"
    option :tier, type: :string, banner: "gold|silver", desc: "Read one lemma tier only (default: both)"
    option :min, type: :numeric, default: Nabu::Query::Collocates::DEFAULT_MIN,
                 desc: "Leave out collocates in fewer passages together (in the passages read)"
    option :limit, type: :numeric, default: Nabu::Query::Collocates::DEFAULT_LIMIT, desc: "Rows shown"
    option :with, type: :string, banner: "LEMMA", desc: "List the passages holding both lemmas"
    def collocates(lemma)
      language = options[:lang].to_s.strip
      raise Thor::Error, "collocates: name the language with --lang (grc, lat…)" if language.empty?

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
        print_collocates(query.run(lemma, language: language, tier: tier, min: options[:min].to_i,
                                          limit: options[:limit].to_i), name)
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
        return nil if tier.nil?
        return tier if Nabu::Query::Collocates::TIERS.include?(tier)

        raise Thor::Error, "collocates: --tier is gold or silver"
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
        say "  together = in the same passage (a verse, sentence or section as the source cuts it), " \
            "not a window of words"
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
