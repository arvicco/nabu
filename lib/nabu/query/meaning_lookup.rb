# frozen_string_literal: true

require "sequel"
require_relative "../normalize"
require_relative "dictionary_language"

module Nabu
  module Query
    # Lookup by meaning (`nabu define --meaning WORD --lang L`): the
    # reverse of define — from a word of a dictionary's DEFINING language
    # ("king", "anger") to the headwords of language L whose definitions
    # carry it. "Which Akkadian words mean king" answers šarru and malku;
    # "which Greek headwords are defined as anger" answers χόλος, μῆνις,
    # ὀργή.
    #
    # == What is read: the definition's leading sense
    #
    # Per entry, two texts, both already in the catalog (no derived lane):
    #   - the short GLOSS the adapter stored (the guide word of an ORACC
    #     glossary, LSJ's first sense, Wiktionary's sense list head);
    #   - the HEAD of the body — its first LEADING_LINES lines, each cut at
    #     LINE_CHARS (ORACC's "1. king", Abbott-Smith's "2. anger, wrath").
    # A citation run deep in an LSJ article is never read: "mentions king
    # somewhere" is not "means king".
    #
    # == Ranking: defined as > among the senses > mentions
    #
    # The query folds one way both sides (Normalize.search_form, no
    # language — the defining language is a metalanguage) and matches
    # whole words only ("king" never finds "kingship", "anger" never
    # "danger"). Each entry takes its best tier:
    #   DEFINED  — the gloss's first sense, or the first numbered sense line
    #              of the body, IS the word (articles a/an/the dropped):
    #              šarru ‘king’, malku "1. king";
    #   SENSE    — the word is one whole sense of the gloss or of a numbered
    #              sense line: μῆνις ‘wrath, anger’, ὀργή "2. anger, wrath",
    #              and the verb sense ὀργίζω ‘to anger’;
    #   MENTION  — the word occurs inside a sense ("vehement anger", "N. of a
    #              king").
    # Entries group by folded headword (one line per word, every dictionary
    # that carries it); groups order by best tier, then by how many
    # dictionaries reach that tier, then by how many carry the word at
    # all, then by headword.
    #
    # == Coverage, stated
    #
    # The scan is scoped to the dictionaries of --lang (its spelling
    # variants through DictionaryLanguage.codes, and its private-use stage
    # tags: akk reaches ORACC's akk-x-neoass glossaries) and pre-filtered in
    # SQL by a LIKE on the gloss and the body head — bounded by the
    # language's shelf, measured under 2 s for the largest (san, 13
    # dictionaries, ~970k entries). The result names every dictionary
    # searched and how many matched: a dictionary that defines in another
    # language (Bailly in French, PW in German) is searched and honestly
    # matches nothing for an English word. Entries carrying a second
    # language only as an entry annotation (the hbo shelf's Aramaic rows)
    # are not reached — the shelf language is the scope.
    class MeaningLookup
      # A blank word or no language: caller-fixable.
      class Error < Nabu::Error; end

      TIERS = %i[defined sense mention].freeze

      # const: how much of a body is its "leading sense" — measured on the
      # held shapes: ORACC sense lines, Abbott-Smith's numbered senses and
      # Middle Liddell's roman ones all sit in the first six lines; a
      # line past LINE_CHARS is a citation run, not a definition.
      LEADING_LINES = 6
      LINE_CHARS = 240
      # const: the body prefix fetched (LEADING_LINES × LINE_CHARS bound).
      HEAD_CHARS = LEADING_LINES * LINE_CHARS

      # const: default headwords printed — a page, not a census.
      DEFAULT_LIMIT = 20

      # A sense-line marker, matched on the FOLDED (lower-case) line: 1. ·
      # 2) · 0. · I. · IV. · A. · a〉 · __2. · "1 " (Apte). Letters only
      # a–h, so "N. of a king" is a sentence, never a marker.
      SENSE_MARK = /\A[\s_—–-]*(?:(?:\d{1,2}|[ivx]{1,4}|[a-h])[.)〉](?=\s|\z)|\d{1,2}(?=\s))\s*/

      # The articles a definition opens with that are not the meaning.
      LEADS = /\A(?:a|an|the)\s+/
      # The infinitive marker: "to anger" is a VERB sense of anger — a
      # listed sense, never "defined as" the noun (type "to anger" for that).
      INFINITIVE = /\Ato\s+/

      # Where one sense of a definition ends and the next begins. A ’
      # between letters is an apostrophe ("king’s compensation" is one
      # sense), never a closing quote.
      SEGMENT_BREAK = /[,;:()\[\]“”"‘«»]|’(?![[:alpha:]])|\s[—–]\s|\s-\s/

      # The query in its three shapes: +raw+ the whole-word matcher over
      # the lower-cased unfolded text (the cheap gate), +folded+ the word as
      # the segments compare it, +matcher+ the whole-word matcher over
      # folded text.
      Probe = Data.define(:raw, :folded, :matcher)

      # One headword's answer: +entries+ are [dictionary_slug, urn, gloss]
      # in rank order, +dictionaries+ the distinct slugs reaching +tier+.
      Headword = Data.define(:headword, :folded, :tier, :gloss, :urn, :dictionaries, :entries)

      # The whole answer: +searched+ is [[slug, language, matched_entries]]
      # for every dictionary scanned, +read+ the candidate entries the SQL
      # prefilter returned.
      Result = Data.define(:word, :language, :headwords, :searched, :read) do
        def matched_dictionaries = searched.count { |_, _, matched| matched.positive? }
        def by_tier(tier) = headwords.select { |headword| headword.tier == tier }
      end

      def self.fold(text) = Normalize.search_form(text.to_s, language: nil)

      def initialize(catalog:)
        @catalog = catalog
      end

      # Every headword of +lang+ whose definition carries +word+, ranked.
      def run(word, lang:)
        word = Normalize.nfc(word.to_s).strip.gsub(/\s+/, " ")
        raise Error, "give a meaning to look up, e.g. --meaning king" if word.empty?
        raise Error, "--meaning needs --lang (the headwords' language, e.g. --lang grc)" if lang.to_s.strip.empty?

        folded = self.class.fold(word)
        dictionaries = dictionaries_for(lang)
        rows = candidates(word, dictionaries.keys)
        probe = Probe.new(raw: whole_word(word.downcase), folded: folded, matcher: whole_word(folded))
        matched = Hash.new(0)
        scored = rows.filter_map do |row|
          tier = tier_of(row, probe)
          next unless tier

          matched[row[:dictionary_id]] += 1
          [row, tier]
        end
        searched = dictionaries.map { |id, (slug, language)| [slug, language, matched[id]] }
        Result.new(word: word, language: lang, headwords: group(scored, dictionaries), searched: searched,
                   read: rows.size)
      end

      private

      # {id => [slug, language]} of the dictionaries --lang names: its
      # spelling variants and their private-use stage tags (akk-x-neoass).
      def dictionaries_for(lang)
        codes = DictionaryLanguage.codes(lang)
        stages = codes.map { |code| Sequel.like(:language, "#{@catalog[:dictionaries].escape_like(code)}-x-%") }
        @catalog[:dictionaries].where(Sequel.|({ language: codes }, *stages))
                               .order(:language, :slug)
                               .select_map(%i[id slug language])
                               .to_h { |id, slug, language| [id, [slug, language]] }
      end

      # The live entries whose gloss or body head carries the word as a
      # substring (SQLite LIKE: ASCII case-insensitive) — the cheap
      # superset the whole-word tiers then judge.
      def candidates(word, dictionary_ids)
        return [] if dictionary_ids.empty?

        pattern = "%#{@catalog[:dictionary_entries].escape_like(word.downcase)}%"
        head = Sequel.function(:substr, :body, 1, HEAD_CHARS)
        @catalog[:dictionary_entries]
          .where(dictionary_id: dictionary_ids, withdrawn: false)
          .where(Sequel.|(Sequel.like(:gloss, pattern), Sequel.like(head, pattern)))
          .select(:id, :dictionary_id, :urn, :headword, :headword_folded, :gloss, head.as(:head))
          .order(:id)
          .all
      end

      # The entry's best tier for the word, or nil. Only a text that
      # carries the word whole in its raw form pays the fold (the SQL
      # substring hits "making", "kingdom" never do): the gloss, and each
      # leading line on its own.
      def tier_of(row, probe)
        gloss = raw_carrier(row[:gloss].to_s, probe)
        lines = leading_lines(row[:head])
        first_sense = lines.index { |line| line.downcase.match?(SENSE_MARK) }
        carriers = lines.each_with_index.filter_map do |line, index|
          folded = raw_carrier(line, probe)
          next unless folded

          sense = folded.match?(SENSE_MARK)
          [sense ? folded.sub(SENSE_MARK, "") : folded, sense, index == first_sense]
        end
        return nil if gloss.nil? && carriers.empty?

        best_tier(gloss, carriers, probe)
      end

      def best_tier(gloss, carriers, probe)
        folded = probe.folded
        gloss_segments = gloss ? segments(gloss) : []
        senses = carriers.select { |_, sense, _| sense }
        first = senses.find { |_, _, first_sense| first_sense }
        return :defined if gloss_segments.first == folded || (first && segments(first.first).first == folded)
        return :sense if sense?(gloss_segments, folded) || senses.any? { |text, _, _| sense?(segments(text), folded) }
        return :mention if (gloss && probe.matcher.match?(gloss)) ||
                           carriers.any? { |text, _, _| probe.matcher.match?(text) }

        nil
      end

      # +text+ folded when its raw form carries the word whole, else nil.
      def raw_carrier(text, probe)
        probe.raw.match?(text.downcase) ? self.class.fold(text) : nil
      end

      def sense?(segments, folded) = segments.any? { |seg| seg == folded || seg.sub(INFINITIVE, "") == folded }

      def whole_word(text) = /(?<![[:alnum:]])#{Regexp.escape(text)}(?![[:alnum:]])/

      # The body head's first non-blank lines, cut at LINE_CHARS (raw).
      def leading_lines(head)
        head.to_s.split("\n").reject { |line| line.strip.empty? }.first(LEADING_LINES)
            .map { |line| line[0, LINE_CHARS] }
      end

      # A definition's senses: split at commas/semicolons/brackets/dashes,
      # each trimmed of trailing stops and a leading article.
      def segments(text)
        text.split(SEGMENT_BREAK).map { |part| part.strip.sub(/[.\s]+\z/, "").sub(LEADS, "") }
                                 .reject(&:empty?)
      end

      def group(scored, dictionaries)
        groups = scored.group_by { |row, _| row[:headword_folded] }
        headwords = groups.map do |folded, members|
          ordered = members.sort_by { |row, tier| [TIERS.index(tier), dictionaries.fetch(row[:dictionary_id]).first] }
          best_row, best_tier = ordered.first
          reaching = ordered.select { |_, tier| tier == best_tier }
                            .map { |row, _| dictionaries.fetch(row[:dictionary_id]).first }.uniq
          entries = ordered.map { |row, _| [dictionaries.fetch(row[:dictionary_id]).first, row[:urn], row[:gloss]] }
          Headword.new(headword: best_row[:headword], folded: folded, tier: best_tier, gloss: best_row[:gloss].to_s,
                       urn: best_row[:urn], dictionaries: reaching, entries: entries)
        end
        headwords.sort_by do |hw|
          [TIERS.index(hw.tier), -hw.dictionaries.size, -hw.entries.map(&:first).uniq.size, hw.folded]
        end
      end
    end
  end
end
