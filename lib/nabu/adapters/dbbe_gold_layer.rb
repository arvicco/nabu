# frozen_string_literal: true

module Nabu
  module Adapters
    # The join of the DBBE linguistic gold standard (Swaelens, De Vos and
    # Lefever, "Linguistic annotation of Byzantine book epigrams", Language
    # Resources and Evaluation 59, 2025; github.com/coswaele/ByzantineGreekDatasets,
    # file lingAnn_GS_medievalGreek.tsv) onto the held dbbe occurrence verses.
    # Pure: rows in, verses in, tokens per (occurrence id, verse order) out.
    #
    # == The upstream file
    #
    # One token per line, three tab-separated columns: the form, a
    # nine-position part-of-speech/morphology tag (the AGDT layout:
    # "n-s---mn-", punctuation "u--------"), the lemma. No ids, no sentence
    # or epigram boundaries: the tokens run on, epigram after epigram, in
    # the order of upstream's sample. 10,044 lines; 8,326 carry a word (a
    # form with a letter in it), the rest are punctuation. The forms are the
    # occurrence text with the editors' abbreviation expansions written out
    # (θ(εο)ῦ → θεοῦ). A literal comma is written quoted, `","` (301 lines,
    # form and lemma alike): a CSV writer's quoting, unwrapped here.
    #
    # == The join (no shared id, so the words carry it)
    #
    # A verse's WORDS are its whitespace-separated pieces with every
    # character that is not a letter or a combining mark removed, NFC,
    # lowercased (so "ἀπό(στολος)" reads ἀπόστολος and "ἀλλ᾽" reads ἀλλ);
    # the gold file's words fold the same way and its punctuation lines drop
    # out of the word stream. Walking the gold words, the longest verse (two
    # words or more) whose words all equal the next words of the stream is
    # matched there. Consecutive matches that sit as consecutive verses of
    # one occurrence form a CHAIN; a chain resolves when exactly one
    # occurrence holds all of it in that order. A chain that several
    # occurrences hold alike (the same epigram copied in several
    # manuscripts) is AMBIGUOUS and attaches nowhere — counted, never
    # guessed. Census against the 2026-11-16 archive: 8,326 words, 7,981
    # matched, 7,609 (91.4%) resolved to one occurrence (229 chains on 208
    # occurrences); 39 chains (372 words) ambiguous; 345 words unmatched.
    #
    # == What a verse gets
    #
    # Every gold line from the verse's first word to its last, plus the
    # punctuation lines just before and after it that the verse's own text
    # carries there (a verse ending "λάτριν·" takes the "·" line). One hash
    # per line, upstream's columns under their own names: "form", "postag",
    # "lemma" — except that punctuation lines (postag starting "u") carry no
    # "lemma" (upstream repeats the mark; the lemma index takes words only).
    class DbbeGoldLayer
      FILENAME = "lingAnn_GS_medievalGreek.tsv"
      PUNCTUATION_TAG = "u"
      QUOTED_COMMA = '","'

      Row = Data.define(:form, :postag, :lemma)
      Census = Data.define(:words, :matched_words, :resolved_words, :resolved_chains, :occurrences,
                           :ambiguous_chains, :ambiguous_words)

      # The upstream file → [Row]. Blank lines are skipped; a line without
      # three columns is a format error.
      def self.read(path)
        SourceRead.utf8_lines(path, label: "dbbe-gold").with_index(1).filter_map do |line, number|
          line = line.chomp.delete_suffix("\r")
          next if line.strip.empty?

          form, postag, lemma, *rest = line.split("\t", -1)
          unless rest.empty? && lemma
            raise Nabu::ParseError, "#{path}:#{number}: expected form, tag and lemma, got #{line.inspect}"
          end

          Row.new(form: Normalize.nfc(unquote(form)), postag: postag, lemma: Normalize.nfc(unquote(lemma)))
        end
      end

      def self.unquote(value) = value == QUOTED_COMMA ? "," : value

      def self.words_of(text)
        text.to_s.split(/\s+/).map { |piece| fold(piece) }.reject(&:empty?)
      end

      def self.fold(piece) = Normalize.nfc(piece).downcase.gsub(/[^\p{L}\p{M}]/, "")

      attr_reader :census

      # +rows+: [Row] in file order. +verses+: occurrence id => [verse] where
      # each verse answers #order and #text (DbbeSqliteReader::Verse).
      def initialize(rows:, verses:)
        @rows = rows
        @verse_text = {}
        @tokens = {}
        word_rows = rows.each_index.reject { |i| self.class.fold(rows[i].form).empty? }
        @words = word_rows.map { |i| self.class.fold(rows[i].form) }
        @word_rows = word_rows
        index_verses(verses)
        attach(chains(matches))
      end

      # The gold tokens of one occurrence verse (0-based upstream order), or nil.
      def tokens_for(occurrence_id, order) = @tokens[[occurrence_id, order]]

      private

      def index_verses(verses)
        @by_head = Hash.new { |hash, key| hash[key] = [] }
        verses.each do |occurrence_id, list|
          list.each do |verse|
            words = self.class.words_of(verse.text)
            next if words.size < 2

            @verse_text[[occurrence_id, verse.order]] = verse.text.to_s
            @by_head[words[0, 2]] << [words, occurrence_id, verse.order]
          end
        end
      end

      # Greedy longest-verse matching over the gold word stream.
      def matches
        found = []
        i = 0
        while i < @words.size - 1
          candidates = @by_head.fetch(@words[i, 2], []).select { |words, *| @words[i, words.size] == words }
          if candidates.empty?
            i += 1
            next
          end
          length = candidates.map { |words, *| words.size }.max
          found << { start: i, length: length,
                     at: candidates.select { |words, *| words.size == length }.map { |_, occ, order| [occ, order] } }
          i += length
        end
        found
      end

      def chains(found)
        chains = []
        current = nil
        found.each do |match|
          if current && current[:end] == match[:start]
            alive = current[:alive].filter_map do |occ, order|
              [occ, order + 1] if match[:at].include?([occ, order + 1])
            end
            unless alive.empty?
              current[:alive] = alive
              current[:matches] << match
              current[:end] = match[:start] + match[:length]
              next
            end
          end
          current = { alive: match[:at], matches: [match], end: match[:start] + match[:length] }
          chains << current
        end
        chains
      end

      def attach(chains)
        resolved, ambiguous = chains.partition { |chain| chain[:alive].map(&:first).uniq.size == 1 }
        resolved.each do |chain|
          occurrence_id, last_order = chain[:alive].first
          first_order = last_order - chain[:matches].size + 1
          chain[:matches].each_with_index do |match, offset|
            key = [occurrence_id, first_order + offset]
            @tokens[key] = verse_tokens(match, @verse_text.fetch(key))
          end
        end
        words = ->(list) { list.sum { |chain| chain[:matches].sum { |match| match[:length] } } }
        @census = Census.new(
          words: @words.size, matched_words: words.call(chains), resolved_words: words.call(resolved),
          resolved_chains: resolved.size, occurrences: resolved.map { |chain| chain[:alive].first.first }.uniq.size,
          ambiguous_chains: ambiguous.size, ambiguous_words: words.call(ambiguous)
        )
      end

      # The verse's rows: its first to last word line, widened over the
      # punctuation lines its own text carries before and after (the
      # editors' expansion parentheses and spacing ignored); a line is
      # never given to two verses.
      def verse_tokens(match, text)
        first_word = @word_rows[match[:start]]
        last_word = @word_rows[match[:start] + match[:length] - 1]
        stripped = Normalize.nfc(text).gsub(/[\s\p{Cf}()]/, "")
        lead = stripped[/\A[^\p{L}]*/]
        tail = stripped[/[^\p{L}]*\z/]
        first = first_word
        first -= 1 while widen?(first - 1) && lead.end_with?(span(first - 1, first_word - 1))
        last = last_word
        last += 1 while widen?(last + 1) && tail.start_with?(span(last_word + 1, last + 1))
        @claimed = last
        (first..last).map { |i| token(@rows[i]) }
      end

      def widen?(index)
        index >= 0 && index < @rows.size && index > (@claimed || -1) && punctuation?(index)
      end

      def span(from, to) = Normalize.nfc(@rows[from..to].map(&:form).join)

      def punctuation?(index) = self.class.fold(@rows[index].form).empty?

      def token(row)
        token = { "form" => row.form, "postag" => row.postag }
        token["lemma"] = row.lemma unless row.postag.start_with?(PUNCTUATION_TAG)
        token
      end
    end
  end
end
