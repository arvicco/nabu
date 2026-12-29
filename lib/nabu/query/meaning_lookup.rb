# frozen_string_literal: true

require "sequel"
require_relative "../normalize"
require_relative "dictionary_language"
require_relative "../store/meaning_index"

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
    # == Where the candidates come from: the meaning index, else the shelf
    #
    # With the meaning lane built (Store::MeaningIndex — one fulltext row
    # per entry over the same gloss and leading lines), the candidates are
    # an index read: the entries carrying the word whole, narrowed inside
    # the MATCH to --lang's languages when given, then fetched back from
    # the catalog by id and judged here. --lang is then optional: without
    # it every dictionary in the lane is searched. A word in more than
    # CANDIDATE_CAP entries is refused as too common to rank inside the
    # budget ("of" sits in 245,000 Sanskrit entries alone) — never
    # half-answered.
    #
    # Without the lane (a library not rebuilt since the lane arrived), the
    # scan is scoped to the dictionaries of --lang and pre-filtered in SQL
    # by a LIKE on the gloss and the body head — bounded by the language's
    # shelf; without --lang the lookup refuses and names the index build,
    # never scanning every shelf.
    #
    # == Coverage, stated
    #
    # The scope is --lang's dictionaries (its spelling variants through
    # DictionaryLanguage.codes, and its private-use stage tags: akk reaches
    # ORACC's akk-x-neoass glossaries), or every dictionary. The result
    # names every dictionary searched and how many matched: a dictionary
    # that defines in another language (Bailly in French, PW in German) is
    # searched and honestly matches nothing for an English word; on an
    # index read, a dictionary whose source the lane does not hold is
    # named as not searched. Entries carrying a second language only as an
    # entry annotation (the hbo shelf's Aramaic rows) are not reached —
    # the shelf language is the scope.
    class MeaningLookup
      # A blank word or no language: caller-fixable.
      class Error < Nabu::Error; end

      TIERS = %i[defined sense mention].freeze

      # The leading-sense bounds are the meaning lane's
      # (Store::MeaningIndex): the scan reads the same lines the index holds.
      LEADING_LINES = Store::MeaningIndex::LEADING_LINES
      LINE_CHARS = Store::MeaningIndex::LINE_CHARS
      HEAD_CHARS = Store::MeaningIndex::HEAD_CHARS

      # const: the most index candidates one lookup judges — sized to the
      # 3-second reader budget (see architecture §11 for the measurement);
      # a word past it is refused as too common.
      CANDIDATE_CAP = 35_000
      # const: ids per catalog fetch (statement bound)
      FETCH_BATCH = 5_000

      NO_INDEX = "--meaning needs --lang until the meaning index is built (the next nabu rebuild builds it, " \
                 "or bundle exec rake index:meaning) — add --lang L (e.g. --lang grc) to search one " \
                 "language's dictionaries"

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
      # in rank order, +dictionaries+ the distinct slugs reaching +tier+,
      # +language+ the best entry's dictionary language.
      Headword = Data.define(:headword, :folded, :language, :tier, :gloss, :urn, :dictionaries, :entries)

      # The whole answer: +searched+ is [[slug, language, matched_entries]]
      # for every dictionary searched, +read+ the candidate entries judged,
      # +via+ :index or :scan, +unindexed+ the in-scope dictionary slugs
      # whose source the meaning lane does not hold (index reads only).
      # +language+ is nil for a lookup across every language. +bounded+ is
      # true when a +budget+ read only the best-ranked candidates and more
      # entries carry the word (the headwords are then a sample).
      # +listings+ maps a headword's urn to its Listing, for the leading
      # headwords #run was asked to list.
      Result = Data.define(:word, :language, :headwords, :searched, :read, :via, :unindexed, :bounded,
                           :listings) do
        def initialize(listings: {}, **) = super

        def listing(headword) = listings[headword.urn]
        def matched_dictionaries = searched.count { |_, _, matched| matched.positive? }
        def by_tier(tier) = headwords.select { |headword| headword.tier == tier }
      end

      def self.fold(text) = Store::MeaningIndex.fold(text)

      def initialize(catalog:, fulltext: nil)
        @catalog = catalog
        @fulltext = fulltext
      end

      # Whether the meaning lane is built in the fulltext handed in.
      def indexed? = !@fulltext.nil? && Store::MeaningIndex.built?(@fulltext)

      # Every headword whose definition carries +word+, ranked — of +lang+,
      # or of every language when +lang+ is nil (index reads only).
      # +exclude_license+ drops the dictionaries of sources in those
      # license classes from the scope (the MCP's never-leak stance).
      # +budget+ (index reads only) bounds the read to that many
      # best-ranked candidates and never refuses a common word — the
      # search --gloss footer's path, where a sample of the leading
      # headwords is the answer and the full lookup is one command away.
      # +listed+ (a count, or nil for every headword) reads the Listing of
      # that many leading headwords into the result (#listings); 0 reads none.
      def run(word, lang:, exclude_license: [], budget: nil, listed: 0)
        word = Normalize.nfc(word.to_s).strip.gsub(/\s+/, " ")
        raise Error, "give a meaning to look up, e.g. king" if word.empty?

        lang = lang.to_s.strip
        lang = nil if lang.empty?
        indexed = indexed?
        raise Error, NO_INDEX if lang.nil? && !indexed

        folded = self.class.fold(word)
        dictionaries = dictionaries_for(lang, exclude_license)
        rows, unindexed, bounded = if indexed
                                     index_candidates(word, folded, lang, dictionaries, budget: budget)
                                   else
                                     [candidates(word, dictionaries.keys), [], false]
                                   end
        probe = Probe.new(raw: whole_word(word.downcase), folded: folded, matcher: whole_word(folded))
        matched = Hash.new(0)
        scored = rows.filter_map do |row|
          tier = tier_of(row, probe)
          next unless tier

          matched[row[:dictionary_id]] += 1
          [row, tier]
        end
        searched = dictionaries.reject { |_, (slug, _, _)| unindexed.include?(slug) }
                               .map { |id, (slug, language, _)| [slug, language, matched[id]] }
        headwords = group(scored, dictionaries, by_language: lang.nil?)
        shown = listed ? headwords.first(listed) : headwords
        Result.new(word: word, language: lang, headwords: headwords, searched: searched,
                   read: rows.size, via: indexed ? :index : :scan, unindexed: unindexed, bounded: bounded,
                   listings: shown.map(&:urn).zip(listings(shown)).to_h)
      end

      # What a headword's entries say of how it is written and how often it
      # is attested: +written+ the written forms (the bodies' "forms:"
      # line; at most WRITTEN_SHOWN, [] when the first is the headword
      # itself), +attestations+ the sum of the counts its glossaries give
      # ("attestations: N", the ORACC glossaries' own instance counts; nil
      # when none counts) — so a word known from three lines of a lexical
      # list reads as a rarity beside the ordinary word.
      Listing = Data.define(:written, :attestations)

      # const: written forms shown per headword — a display bound
      WRITTEN_SHOWN = 2

      # One Listing per headword of +headwords+, in order; one read of the
      # entries' bodies for them all.
      def listings(headwords)
        urns = headwords.flat_map { |hw| hw.entries.map { |entry| entry[1] } }.uniq
        bodies = urns.each_slice(FETCH_BATCH).with_object({}) do |slice, out|
          out.merge!(@catalog[:dictionary_entries].where(urn: slice).select_hash(:urn, :body))
        end
        headwords.map { |hw| listing(hw, hw.entries.map { |entry| bodies[entry[1]].to_s }) }
      end

      private

      def listing(headword, bodies)
        forms = bodies.filter_map { |body| body[/^forms: (.+)$/, 1] }.first.to_s.split(", ").map(&:strip)
        forms = [] if forms.first.nil? || Normalize.nfc(forms.first) == Normalize.nfc(headword.headword)
        counts = bodies.filter_map { |body| body[/^attestations: (\d+)$/, 1]&.to_i }
        Listing.new(written: forms.first(WRITTEN_SHOWN), attestations: counts.empty? ? nil : counts.sum)
      end

      # {id => [slug, language, source_slug]} of the dictionaries --lang
      # names (its spelling variants and their private-use stage tags:
      # akk-x-neoass), or of every dictionary when +lang+ is nil; the
      # sources of +exclude_license+ classes left out.
      def dictionaries_for(lang, exclude_license)
        dictionary = Sequel[:dictionaries]
        scope = @catalog[:dictionaries].join(:sources, id: dictionary[:source_id])
        if lang
          codes = DictionaryLanguage.codes(lang)
          stages = codes.map do |code|
            Sequel.like(dictionary[:language], "#{@catalog[:dictionaries].escape_like(code)}-x-%")
          end
          scope = scope.where(Sequel.|({ dictionary[:language] => codes }, *stages))
        end
        scope = scope.exclude(Sequel[:sources][:license_class] => exclude_license) unless exclude_license.empty?
        scope.order(dictionary[:language], dictionary[:slug])
             .select(dictionary[:id], dictionary[:slug], dictionary[:language], Sequel[:sources][:slug].as(:source))
             .to_h { |row| [row[:id], [row[:slug], row[:language], row[:source]]] }
      end

      # The index read: the live entries of the scoped dictionaries whose
      # indexed senses carry the word, fetched back by id in the scan's row
      # shape. Returns [rows, unindexed_slugs, bounded]; refuses past
      # CANDIDATE_CAP unless a +budget+ bounds the read to the best-ranked.
      def index_candidates(word, folded, lang, dictionaries, budget: nil)
        in_lane = Store::MeaningIndex.scope_slugs(@fulltext)
        unindexed = dictionaries.values.reject { |_, _, source| in_lane.include?(source) }.map(&:first)
        return [[], unindexed, false] if dictionaries.empty?

        languages = lang ? dictionaries.values.map { |_, language, _| language }.uniq : nil
        if budget
          ids = Store::MeaningIndex.candidate_ids(@fulltext, folded, languages: languages, limit: budget + 1,
                                                                     ranked: true)
          return [fetch_entries(ids.first(budget), dictionaries.keys), unindexed, ids.size > budget]
        end

        ids = Store::MeaningIndex.candidate_ids(@fulltext, folded, languages: languages, limit: CANDIDATE_CAP + 1)
        if ids.size > CANDIDATE_CAP
          narrow = lang ? "" : ", or --lang L to search one language"
          raise Error, "‘#{word}’ is in more than #{CANDIDATE_CAP} entries' leading senses — too common to " \
                       "rank; give a rarer word#{narrow}"
        end

        [fetch_entries(ids, dictionaries.keys), unindexed, false]
      end

      def fetch_entries(ids, dictionary_ids)
        head = Sequel.function(:substr, :body, 1, HEAD_CHARS)
        ids.each_slice(FETCH_BATCH).flat_map do |batch|
          @catalog[:dictionary_entries]
            .where(id: batch, dictionary_id: dictionary_ids, withdrawn: false)
            .select(:id, :dictionary_id, :urn, :headword, :headword_folded, :gloss, head.as(:head))
            .order(:id).all
        end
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

      # The body head's leading lines — the lane's own extraction.
      def leading_lines(head) = Store::MeaningIndex.leading_lines(head)

      # A definition's senses: split at commas/semicolons/brackets/dashes,
      # each trimmed of trailing stops and a leading article.
      def segments(text)
        text.split(SEGMENT_BREAK).map { |part| part.strip.sub(/[.\s]+\z/, "").sub(LEADS, "") }
                                 .reject(&:empty?)
      end

      # One group per folded headword; across languages (+by_language+, the
      # lookup without --lang) per base language and folded headword too, so
      # two languages' homographs never share a line (a stage tag joins its
      # language: akk-x-neoass groups under akk).
      def group(scored, dictionaries, by_language: false)
        groups = scored.group_by do |row, _|
          folded = row[:headword_folded]
          by_language ? [dictionaries.fetch(row[:dictionary_id])[1].split("-x-").first, folded] : folded
        end
        headwords = groups.map do |key, members|
          ordered = members.sort_by { |row, tier| [TIERS.index(tier), dictionaries.fetch(row[:dictionary_id]).first] }
          best_row, best_tier = ordered.first
          reaching = ordered.select { |_, tier| tier == best_tier }
                            .map { |row, _| dictionaries.fetch(row[:dictionary_id]).first }.uniq
          entries = ordered.map { |row, _| [dictionaries.fetch(row[:dictionary_id]).first, row[:urn], row[:gloss]] }
          Headword.new(headword: best_row[:headword], folded: by_language ? key.last : key,
                       language: dictionaries.fetch(best_row[:dictionary_id])[1], tier: best_tier,
                       gloss: best_row[:gloss].to_s, urn: best_row[:urn], dictionaries: reaching, entries: entries)
        end
        headwords.sort_by do |hw|
          [TIERS.index(hw.tier), -hw.dictionaries.size, -hw.entries.map(&:first).uniq.size, hw.folded]
        end
      end
    end
  end
end
