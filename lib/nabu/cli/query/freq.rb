# frozen_string_literal: true

require_relative "../../query/word_freq"
require_relative "../tool_json"

# Nabu::CLI — `nabu freq` (a frequency list of words or lemmas). A partial
# of lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    desc "freq [URN] [--lang CODE] [--source SLUG] [--lemma]",
         "The commonest words or lemmas of a language, a source or a document, with counts and per million"
    long_desc <<~HELP, wrap: false
      A frequency list: the commonest words of a language (--lang), a source
      (--source) or one document (URN), each with its count and its rate
      per million words.

      WORD FORMS are counted as the search index folds the text (no accents,
      one case, as `search` matches): exact for a document or a scope of up
      to #{Nabu::Query::WordFreq::SAMPLE} passages; a larger scope is read through a seeded sample of
      that many passages, and the answer says so with the sample's size and
      seed (--seed N draws another). --from/--to/--century narrow by date;
      --tier core|print|all names the index tier (core by default).

      LEMMAS (--lemma) are dictionary forms: a language's from the prepared
      lemma tables (exact; --century narrows; --source reads one source), a
      document's from its passages' lemmas (exact; one attestation per lemma
      per passage). --tier gold|silver reads one grade.

      Each word is shown as the passages read write it most often. A
      language's list counts a text once: another edition of a work, or a
      treebank's copy of a sentence held elsewhere, is left out (where the
      list of copies is built); --source or a URN reads every passage of
      that holding. A language's size is exact where the prepared word
      counts are built, else estimated and said so.

      Examples:
        nabu freq --lang grc --lemma
        nabu freq urn:nabu:diorisis:0012:001 --lemma
        nabu freq --source sblgnt
        nabu freq --lang lat --century 4 --limit 50
    HELP
    option :lang, type: :string, banner: "CODE", desc: "The language: grc, lat…"
    option :source, type: :string, banner: "SLUG", desc: "One source"
    option :lemma, type: :boolean, default: false, desc: "Count lemmas (dictionary forms), not word forms"
    option :from, type: :numeric, banner: "YEAR", desc: "Word forms: earliest date (signed year)"
    option :to, type: :numeric, banner: "YEAR", desc: "Word forms: latest date (signed year)"
    option :century, type: :numeric, banner: "N", desc: "One century (6, -2)"
    option :tier, type: :string, banner: "TIER", desc: "core, print or all (the index tier); gold or silver (lemmas)"
    option :seed, type: :numeric, banner: "N", desc: "Word forms: the sample's seed"
    option :limit, type: :numeric, default: Nabu::Query::WordFreq::DEFAULT_LIMIT, desc: "Rows shown"
    option :json, type: :boolean, default: false, desc: Nabu::CLI::ToolJson::OPTION_HELP
    def freq(urn = nil)
      return print_tool_json("freq", urn) if options[:json]

      table = self.class.all_commands.fetch("freq").options
      args = ToolJson.arguments("nabu_freq", word: urn, options: options, table: table, command: "freq")
      record = ToolJson.record(mcp_tools(Nabu::Config.load, settle_vectors: false).call("nabu_freq", args))
      print_freq(record)
    rescue Nabu::MCP::Tools::InvalidArguments => e
      raise Thor::Error, "freq: #{e.message}"
    end

    no_commands do
      def print_freq(record)
        return say("freq: #{record['note']}") if record["note"] && !record["rows"]
        return say("freq: #{record['scope']} holds nothing to count") if record["status"] == "empty"

        say "frequency list of #{record['scope']} — #{record['unit']}"
        say "  #{freq_counted_line(record)}"
        say "  copies: #{record['copies']}"
        say ""
        print_freq_table(record)
        say ""
        kind = record["unit"] == "lemmas" ? "lemmas" : "words"
        of = record["distinct"] ? " of #{commafy(record['distinct'])} different #{kind}" : ""
        say "  #{record['rows'].size} shown#{of} · /M = per million"
      end

      def freq_counted_line(record)
        counted = "#{commafy(record['total'])} #{record['counted']} counted"
        return "#{counted}, every one" if record["whole"]

        sample = record["sample"]
        line = "#{counted} in a seeded sample of #{commafy(sample['passages'])} of its " \
               "#{commafy(record['scope_passages'])} passages (seed #{sample['seed']}); the counts are the " \
               "sample's, the rates per million read off its words"
        record["partial"] ? "#{line} — partial: the time budget stopped the sample early" : line
      end

      def print_freq_table(record)
        key = record["unit"] == "lemmas" ? "lemma" : "word"
        width = [record["rows"].map { |row| Nabu::Display.width(row[key]) }.max.to_i, 5].max
        say "    #{'#'.rjust(3)}  #{Nabu::Display.ljust(key, width)}  #{'count'.rjust(10)}  #{'/M'.rjust(9)}"
        record["rows"].each_with_index do |row, i|
          say "    #{(i + 1).to_s.rjust(3)}  #{Nabu::Display.ljust(row[key], width)}  " \
              "#{commafy(row['count']).rjust(10)}  #{format('%.1f', row['per_million']).rjust(9)}"
        end
      end
    end
  end
end
