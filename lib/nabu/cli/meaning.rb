# frozen_string_literal: true

# Nabu::CLI — lookup by meaning: `define --meaning WORD [--lang L]` (the
# headwords whose definitions carry WORD) and the dictionary block of
# `search --gloss WORD --lang L`. Both read Query::MeaningLookup — gloss +
# leading senses, through the meaning index when built, else the
# language's own shelf. Carved out of
# lib/nabu/cli.rb, the registry that loads it.
module Nabu
  class CLI < Thor
    # const: dictionaries named on one headword line before "+n more".
    MEANING_DICTIONARIES_SHOWN = 4
    # const: a shelf this small lists its dictionaries by name in the
    # coverage line; a larger one (akk: 200+ ORACC glossaries) is counted.
    MEANING_NAMED_SHELF = 15
    # const: headwords the search --gloss dictionary block names.
    MEANING_SEARCH_BLOCK = 8

    MEANING_TIER_HEADS = { defined: "defined as ‘%s’:", sense: "‘%s’ among the senses:",
                           mention: "‘%s’ mentioned inside a sense:" }.freeze

    no_commands do
      # define's --limit default is an ENTRY count (5); a meaning page
      # counts headwords, so the untouched default reads as the meaning
      # page's own (MeaningLookup::DEFAULT_LIMIT).
      def define_by_meaning(word, lemma:)
        raise Thor::Error, "define: give a lemma or --meaning, not both" unless lemma.empty?
        raise Thor::Error, "define: --meaning and --root are separate lookups" if options[:root]

        result = meaning_lookup(word, command: "define")
        limit = options[:limit].to_i
        limit = Nabu::Query::MeaningLookup::DEFAULT_LIMIT if limit == Nabu::Query::Define::DEFAULT_LIMIT
        print_meaning_result(result, limit: options[:long] ? nil : limit)
      end

      # Run the lookup on the live catalog and, when built, the meaning
      # lane of the fulltext index (usage errors become Thor's).
      def meaning_lookup(word, command:)
        config = Nabu::Config.load
        catalog = open_catalog(config)
        raise Thor::Error, "no corpus — run nabu sync or nabu rebuild" unless catalog
        unless catalog.table_exists?(:dictionary_entries)
          raise Thor::Error, "#{command}: no dictionary shelf in this catalog yet"
        end

        fulltext = open_fulltext(config)
        Nabu::Query::MeaningLookup.new(catalog: catalog, fulltext: fulltext).run(word, lang: options[:lang])
      rescue Nabu::Query::MeaningLookup::Error => e
        raise Thor::Error, "#{command}: #{e.message}"
      ensure
        fulltext&.disconnect
        catalog&.disconnect
      end

      def print_meaning_result(result, limit:)
        word = result.word
        if result.headwords.empty?
          say "no #{result.language || 'dictionary'} headword is defined with ‘#{word}’ " \
              "(gloss and leading senses, whole word)"
        else
          shown = limit ? result.headwords.first(limit) : result.headwords
          shown.chunk_while { |a, b| a.tier == b.tier }.each do |run|
            say format(MEANING_TIER_HEADS.fetch(run.first.tier), word)
            run.each { |headword| say meaning_line(headword, tag: result.language.nil?) }
          end
          hidden = result.headwords.size - shown.size
          if hidden.positive?
            say "… #{hidden} more #{hidden == 1 ? 'headword' : 'headwords'} (--long lists all; --limit raises the cap)"
          end
        end
        say meaning_coverage(result)
        unless result.unindexed.empty?
          say "not searched (not in the meaning index yet): #{result.unindexed.size} " \
              "#{result.unindexed.size == 1 ? 'dictionary' : 'dictionaries'} — " \
              "#{result.unindexed.first(MEANING_NAMED_SHELF).join(', ')}"
        end
        say "open one: nabu define <headword> --lang #{result.language || '<language>'}" unless result.headwords.empty?
      end

      # +tag+ names the headword's language (a lookup across languages).
      def meaning_line(headword, tag: false)
        names = headword.dictionaries.first(MEANING_DICTIONARIES_SHOWN).join(", ")
        more = headword.dictionaries.size - MEANING_DICTIONARIES_SHOWN
        names += " +#{more} more" if more.positive?
        language = tag ? " [#{headword.language}]" : ""
        "  #{headword.headword}#{language} ‘#{truncate_gloss(headword.gloss, width: 60)}’ — #{names}"
      end

      # What was searched and what matched: named on a small shelf, counted
      # on a large one.
      def meaning_coverage(result)
        searched = result.searched
        noun = searched.size == 1 ? "dictionary" : "dictionaries"
        scope = result.language ? "#{result.language} #{noun}" : "#{noun} of every language"
        line = "searched #{searched.size} #{scope}, #{result.matched_dictionaries} matched"
        counted = searched.size > MEANING_NAMED_SHELF && !options[:long]
        return "#{line} (#{result.read} candidate entries read)" if counted

        hits, misses = searched.partition { |_, _, matched| matched.positive? }
        parts = hits.map { |slug, _, matched| "#{slug} #{matched}" }
        parts << "no match: #{misses.map(&:first).join(', ')}" unless misses.empty?
        parts.empty? ? line : "#{line}: #{parts.join(' · ')}"
      end

      # The search --gloss block: with --lang, the dictionary headwords
      # DEFINED with the word (the leading tiers, a handful); without, the
      # pointer (a whole-shelf scan is no search footer).
      def print_gloss_dictionary_block(word)
        unless options[:lang]
          say "dictionary definitions: nabu define --meaning #{word} --lang <code>"
          return
        end

        result = meaning_lookup(word, command: "search")
        leading = result.headwords.reject { |headword| headword.tier == :mention }
        unless leading.empty?
          names = leading.first(MEANING_SEARCH_BLOCK).map(&:headword).join(", ")
          more = leading.size - MEANING_SEARCH_BLOCK
          names += " … +#{more}" if more.positive?
          say "dictionary headwords defined with ‘#{word}’ [#{result.language}]: #{names}"
        end
        say "every sense: nabu define --meaning #{word} --lang #{result.language} " \
            "(#{result.headwords.size} headwords in #{result.matched_dictionaries} of " \
            "#{result.searched.size} dictionaries)"
      end
    end
  end
end
