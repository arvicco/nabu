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
    # const: candidate entries the block reads without --lang, best-ranked
    # first. The full read of a common word across every language judges
    # up to the 35,000-entry cap and cost 1.4–1.85 s on a 1.7 s command
    # (2026-12-23: 23,408 entries carry "king"); the 2,000 best-ranked
    # come back in a few hundred milliseconds and hold the defined-as
    # headwords the block names.
    MEANING_SEARCH_BUDGET = 2_000

    MEANING_TIER_HEADS = { defined: "defined as ‘%s’:", sense: "‘%s’ among the senses:",
                           mention: "‘%s’ mentioned inside a sense:" }.freeze

    no_commands do
      # define's --limit default is an ENTRY count (5); a meaning page
      # counts headwords, so the untouched default reads as the meaning
      # page's own (MeaningLookup::DEFAULT_LIMIT).
      def define_by_meaning(word, lemma:)
        raise Thor::Error, "define: give a lemma or --meaning, not both" unless lemma.empty?
        raise Thor::Error, "define: --meaning and --root are separate lookups" if options[:root]

        limit = options[:limit].to_i
        limit = Nabu::Query::MeaningLookup::DEFAULT_LIMIT if limit == Nabu::Query::Define::DEFAULT_LIMIT
        limit = nil if options[:long]
        result = meaning_lookup(word, command: "define", listed: limit)
        print_meaning_result(result, limit: limit)
      end

      # Run the lookup on the live catalog and, when built, the meaning
      # lane of the fulltext index (usage errors become Thor's).
      def meaning_lookup(word, command:, budget: nil, listed: 0)
        config = Nabu::Config.load
        catalog = open_catalog(config)
        raise Thor::Error, "no corpus — run nabu sync or nabu rebuild" unless catalog
        unless catalog.table_exists?(:dictionary_entries)
          raise Thor::Error, "#{command}: no dictionary shelf in this catalog yet"
        end

        fulltext = open_fulltext(config)
        Nabu::Query::MeaningLookup.new(catalog: catalog, fulltext: fulltext)
                                  .run(word, lang: options[:lang], budget: budget, listed: listed)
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
            run.each do |headword|
              say meaning_line(headword, tag: result.language.nil?, listing: result.listing(headword))
            end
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

      # +tag+ names the headword's language (a lookup across languages);
      # +listing+ (MeaningLookup::Listing) its written form and the
      # attestations its glossaries count, so a lexical-list rarity reads
      # as one ("i ‘king’ (written i₉ · 3 attestations)").
      def meaning_line(headword, tag: false, listing: nil)
        names = headword.dictionaries.first(MEANING_DICTIONARIES_SHOWN).join(", ")
        more = headword.dictionaries.size - MEANING_DICTIONARIES_SHOWN
        names += " +#{more} more" if more.positive?
        language = tag ? " [#{headword.language}]" : ""
        "  #{headword.headword}#{language} ‘#{truncate_gloss(headword.gloss, width: 60)}’" \
          "#{meaning_listing(listing)} — #{names}"
      end

      def meaning_listing(listing)
        return "" if listing.nil?

        parts = []
        parts << "written #{listing.written.join(', ')}" unless listing.written.empty?
        if listing.attestations
          count = listing.attestations
          parts << "#{count.to_s.gsub(/\B(?=(\d{3})+\z)/, ',')} #{count == 1 ? 'attestation' : 'attestations'}"
        end
        parts.empty? ? "" : " (#{parts.join(' · ')})"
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

      # The search --gloss block: the dictionary headwords DEFINED with the
      # word (the leading tiers, a handful) — of --lang, or without it of
      # every language through the meaning index, read within
      # MEANING_SEARCH_BUDGET best-ranked entries (a sample, said so, when
      # more carry the word). Without --lang and without the index, the
      # pointer: a whole-shelf scan is no search footer.
      def print_gloss_dictionary_block(word)
        lang = options[:lang]
        result = lang ? meaning_lookup(word, command: "search") : gloss_block_across_languages(word)
        return say("dictionary definitions: nabu define --meaning #{word} --lang <code>") unless result

        leading = result.headwords.reject { |headword| headword.tier == :mention }
        unless leading.empty?
          names = leading.first(MEANING_SEARCH_BLOCK)
                         .map { |headword| lang ? headword.headword : "#{headword.headword} [#{headword.language}]" }
          more = leading.size - MEANING_SEARCH_BLOCK
          line = names.join(", ")
          line += " … +#{more}" if more.positive? && !result.bounded
          line += " …" if result.bounded
          scope = lang ? "[#{result.language}]" : "(every language)"
          say "dictionary headwords defined with ‘#{word}’ #{scope}: #{line}"
        end
        say gloss_block_pointer(word, result)
      end

      # The block's lookup across every language, or nil when the meaning
      # index is not built.
      def gloss_block_across_languages(word)
        fulltext = open_fulltext(Nabu::Config.load)
        return nil unless fulltext && Nabu::Store::MeaningIndex.built?(fulltext)

        meaning_lookup(word, command: "search", budget: MEANING_SEARCH_BUDGET)
      ensure
        fulltext&.disconnect
      end

      def gloss_block_pointer(word, result)
        command = "nabu define --meaning #{word}#{" --lang #{result.language}" if result.language}"
        if result.bounded
          "every sense: #{command} (the line above samples the #{result.read} best-ranked of more entries; " \
            "--lang L for one language)"
        else
          tail = result.language ? "" : "; --lang L for one language"
          "every sense: #{command} (#{result.headwords.size} headwords in #{result.matched_dictionaries} of " \
            "#{result.searched.size} dictionaries#{tail})"
        end
      end
    end
  end
end
