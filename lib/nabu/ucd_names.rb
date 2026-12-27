# frozen_string_literal: true

module Nabu
  module Ucd
    # The name entry point over the UCD seam: a reader types a Unicode name
    # ("PHOENICIAN LETTER ALF"), a word of one ("fehu"), a chart alias
    # ("aleph") or a near miss ("PHOENICIAN LETTER ALEF") and reaches the
    # sign. Built once per seam from what the seam already holds — the
    # UnicodeData names, the formal NameAliases rows and the NamesList
    # charts' informal "= …" aliases — so no new file is read.
    #
    # Also the "same letter" grouping: the forms of one letter that Unicode
    # encodes apart and names alike, differing only in a case word
    # (GEORGIAN LETTER AN · GEORGIAN CAPITAL LETTER AN · GEORGIAN SMALL
    # LETTER AN · GEORGIAN MTAVRULI CAPITAL LETTER AN — mkhedruli,
    # asomtavruli, nuskhuri, mtavruli). The simple case mappings link only
    # two of these; the names link all four.
    class NameIndex
      # The words that mark a letter's case or case-like form inside a name;
      # dropping them leaves the letter's own name.
      CASE_WORDS = %w[CAPITAL SMALL MTAVRULI].freeze

      # The ideograph families whose names are derived from the code point
      # (UnicodeData lists only the range ends).
      DERIVED = /\A(?:CJK UNIFIED IDEOGRAPH|CJK COMPATIBILITY IDEOGRAPH|TANGUT IDEOGRAPH)-(\h{4,6})\z/

      def initialize(by_cp, aliases:, chart_aliases:)
        @exact = {}
        @words = Hash.new { |hash, key| hash[key] = [] }
        @letters = Hash.new { |hash, key| hash[key] = [] }
        @names = {}
        by_cp.each_value do |char|
          next if char.name.start_with?("<")

          @names[char.codepoint] = char.name
          add(char.name, char.codepoint)
          @letters[letter_key(char.name)] << char.codepoint
        end
        aliases.each { |cp, rows| rows.each { |row| add(row.name, cp) } }
        owners = add_chart_aliases(chart_aliases)
        @words.each_value(&:uniq!)
        owners.each { |key, cps| @exact[key] ||= cps.first if matching(key) == cps.uniq }
        @vocabulary = @words.keys
      end

      def self.key(text) = text.to_s.upcase.strip.squeeze(" ")

      # The one code point a whole name (or alias) names, or nil.
      def exact(text)
        key = NameIndex.key(text)
        return Integer(Regexp.last_match(1), 16) if key.match(DERIVED)

        @exact[key]
      end

      # Every code point whose names carry ALL the typed words, in code
      # point order.
      def matching(text)
        words = tokens(text)
        return [] if words.empty?

        sets = words.map { |word| @words.fetch(word, nil) }
        return [] if sets.any?(&:nil?)

        sets.reduce { |acc, set| acc & set }.sort
      end

      # The names nearest a typed one that matches nothing: the names
      # sharing the most typed words, exactly or within a small spelling
      # distance, the closest spellings first.
      def nearest(text, limit:)
        words = tokens(text)
        scores = Hash.new { |hash, key| hash[key] = [0, 0] }
        words.each do |word|
          near_words(word).each do |(candidate, distance)|
            @words.fetch(candidate).each do |cp|
              score = scores[cp]
              score[0] += 1
              score[1] += distance
            end
          end
        end
        scores.select { |cp, _| @names.key?(cp) }
              .min_by(limit) { |cp, (covered, distance)| [-covered, distance, @names.fetch(cp).length, cp] }
              .map(&:first)
      end

      # The other code points that name the same letter in another case or
      # form (never the sign itself).
      def same_letter(codepoint)
        name = @names[codepoint] or return []

        @letters.fetch(letter_key(name), []) - [codepoint]
      end

      private

      def add(text, codepoint)
        key = NameIndex.key(text)
        @exact[key] ||= codepoint
        tokens(key).each { |word| @words[word] << codepoint }
      end

      # The charts' informal aliases are not unique, and their words often
      # name many signs ("= alef" stands under Old South Arabian ALEF only,
      # but a hundred letters are named ALEF): one answers as a whole name
      # only when its words name that one sign; its words always count.
      # Returns alias key → the signs it stands under.
      def add_chart_aliases(chart_aliases)
        owners = Hash.new { |hash, key| hash[key] = [] }
        chart_aliases.each do |cp, names|
          names.each do |name|
            owners[NameIndex.key(name)] << cp
            tokens(name).each { |word| @words[word] << cp }
          end
        end
        owners
      end

      def tokens(text)
        NameIndex.key(text).split.flat_map { |word| word.include?("-") ? [word, *word.split("-")] : [word] }
                                 .reject(&:empty?).uniq
      end

      def letter_key(name) = (name.split - CASE_WORDS).join(" ")

      # The vocabulary words within reach of +word+: the word itself at
      # distance 0 and the words a letter or two away (one for short
      # words) — a typed word that is real elsewhere (ALEF, Hebrew) can
      # still be the near miss of the name meant (ALF, Phoenician).
      def near_words(word)
        reach = word.length <= 4 ? 1 : 2
        @vocabulary.filter_map do |candidate|
          next if (candidate.length - word.length).abs > reach

          distance = DidYouMean::Levenshtein.distance(word, candidate)
          [candidate, distance] if distance <= reach
        end
      end
    end
  end
end
