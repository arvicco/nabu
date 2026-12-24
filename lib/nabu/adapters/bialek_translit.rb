# frozen_string_literal: true

require_relative "../xct"
require_relative "../normalize"

module Nabu
  module Adapters
    # Joanna Bialek's romanization of Old Tibetan → Unicode Tibetan script
    # (the bialek-annals source). Her scheme is letter for letter the
    # Wylie alphabet in Indological dress:
    #
    #   Bialek  k kh g ṅ  č  čh ǰ ñ  t th d n p ph b m c  ch  ȷ  w ź  z ɣ y r l ś  s h q
    #   Wylie   k kh g ng c  ch j ny t th d n p ph b m ts tsh dz w zh z ' y r l sh s h a(chen)
    #
    # vowels a i u e o, ī the reversed gi gu (Wylie -i, OTDO's I), ṃ the
    # anusvara (Wylie M); "g.y" keeps Wylie's prefix dot. The romanization
    # writes every letter and no stacking, so the one non-trivial step is
    # Wylie's: finding which consonants before the vowel are a prefix, which
    # are stacked, and which letters after it are suffixes. That is the
    # classical syllable grammar — prefixes g d b m ', superscripts r l s,
    # subscripts y r l w — applied as Wylie's own convention applies it (two
    # letters that can stack are a stack unless the prefix dot says
    # otherwise). Contracted syllables ("gśegso", "bźugste", "naɣī") are
    # read as the manuscripts write them: the suffix letters stay full and
    # the last letters before a further vowel are a new stack carrying it.
    #
    # The script tables are the house's own (Nabu::Xct, inverted), so a
    # converted syllable reads back through Xct to the Wylie this scheme
    # names. Anything the grammar does not cover — an illegible slot
    # ("[-]", "–"), a letter outside the scheme, a cluster no reading fits —
    # returns nil: the caller keeps the romanization, never a guess.
    module BialekTranslit
      # Longest first: the aspirates before their bare letters.
      LETTERS = [
        %w[čh ch], %w[kh kh], %w[th th], %w[ph ph], %w[ch tsh],
        %w[k k], %w[g g], %w[ṅ ng], %w[č c], %w[ǰ j], %w[ñ ny], %w[t t], %w[d d],
        %w[n n], %w[p p], %w[b b], %w[m m], %w[c ts], %w[ȷ dz], %w[w w], %w[ź zh],
        %w[z z], %w[ɣ '], %w[y y], %w[r r], %w[l l], %w[ś sh], %w[s s], %w[h h],
        %w[q A]
      ].freeze
      VOWELS = { "a" => "a", "i" => "i", "u" => "u", "e" => "e", "o" => "o", "ī" => "-i" }.freeze
      ANUSVARA = "ṃ"
      EDITORIAL = /[\[\]{}]/
      ILLEGIBLE = /[-–?]/

      PREFIXES = %w[g d b m '].freeze
      SUPERSCRIPTS = %w[r l s].freeze
      SUBSCRIPTS = %w[y r l w].freeze

      # Wylie letter → full form / subjoined form (Nabu::Xct's tables
      # inverted; "A" is the a-chen, which never subjoins).
      FULL = Xct::CONSONANTS.invert.merge("A" => "ཨ").freeze
      SUBJOINED = Xct::SUBJOINED.invert.freeze
      VOWEL_SIGNS = { "i" => "ི", "u" => "ུ", "e" => "ེ", "o" => "ོ",
                      "-i" => "ྀ" }.freeze
      ANUSVARA_SIGN = "ཾ"
      CARRIER = "ཨ"

      module_function

      # The script form of one romanized syllable, or nil.
      def syllable(text)
        units = units(text) or return nil
        render(units)
      end

      # The script form of a lemma (a name or a phrase): case folded,
      # spaces and hyphens as syllable breaks, every syllable converted or
      # nil for the whole.
      def word(text)
        return nil if text.nil?

        parts = Normalize.nfc(text.to_s).downcase.split(/[\s-]+/).reject(&:empty?)
        return nil if parts.empty?

        converted = parts.map { |part| syllable(part) }
        converted.all? ? converted.join("་") : nil
      end

      # The Wylie spelling of one romanized syllable (letter for letter), or
      # nil — the form the search fold reads the script back to.
      def to_ewts(text)
        units = units(text) or return nil
        units.map do |kind, value|
          case kind
          when :c then value == "A" ? "a" : value
          when :v then value
          when :m then "M"
          when :dot then "."
          end
        end.join
      end

      # [[:c, wylie] | [:v, vowel] | [:m] | [:dot]] for +text+, or nil.
      def units(text)
        return nil if text.nil?

        source = Normalize.nfc(text.to_s).downcase.gsub(EDITORIAL, "")
        return nil if source.empty? || source.match?(ILLEGIBLE)

        units = []
        index = 0
        while index < source.length
          read = read_unit(source, index) or return nil
          unit, width = read
          units << unit
          index += width
        end
        units
      end

      def read_unit(source, index)
        LETTERS.each do |bialek, wylie|
          return [[:c, wylie], bialek.length] if source[index, bialek.length] == bialek
        end
        char = source[index]
        return [[:v, VOWELS.fetch(char)], 1] if VOWELS.key?(char)
        return [[:m], 1] if char == ANUSVARA
        return [[:dot], 1] if char == "."

        nil
      end

      # Segments: the consonant run before each vowel (with the vowels that
      # follow it), then the closing consonants.
      def render(units)
        first_vowel = units.index { |kind, _| kind == :v } or return nil
        initial = units[0...first_vowel]
        dotted = initial.index { |kind, _| kind == :dot }
        initial = initial.reject { |unit| unit.first == :dot }
        return nil if initial.any? { |kind, _| kind != :c }

        out = initial_cluster(initial.map(&:last), dotted: !dotted.nil?) or return nil
        rest = units[first_vowel..]
        tail(out, rest)
      end

      # A vowel sits on the letter before it ("a" is inherent); a second
      # vowel with no consonant between sits on the same letter ("poe").
      def tail(out, rest)
        pending = []
        rest.each do |kind, value|
          case kind
          when :v
            unless pending.empty?
              run = medial_run(pending) or return nil
              out += run
              pending = []
            end
            out += VOWEL_SIGNS.fetch(value) unless value == "a"
          when :m then out += ANUSVARA_SIGN
          when :c then pending << value
          else return nil
          end
        end
        return nil unless pending.all? { |letter| FULL.key?(letter) }

        out + pending.map { |letter| FULL[letter] }.join
      end

      # Prefix + root stack for the run before the first vowel; nil when no
      # reading fits. An empty run is the a-chen carrying the vowel.
      def initial_cluster(letters, dotted:)
        return CARRIER if letters.empty?
        return nil unless letters.all? { |letter| FULL.key?(letter) }

        if dotted
          return nil unless letters.length == 2 && PREFIXES.include?(letters[0])

          return FULL[letters[0]] + FULL[letters[1]]
        end
        case letters.length
        when 1 then FULL[letters[0]]
        when 2 then two(letters)
        when 3 then three(letters)
        when 4 then four(letters)
        end
      end

      def two(letters)
        return stack(letters) if stackable?(letters)
        return FULL[letters[0]] + FULL[letters[1]] if PREFIXES.include?(letters[0])

        nil
      end

      def three(letters)
        if PREFIXES.include?(letters[0]) && stackable?(letters[1..]) && !stackable?(letters)
          prefixed(letters)
        elsif stackable?(letters)
          stack(letters)
        end
      end

      def four(letters)
        return nil unless PREFIXES.include?(letters[0]) && stackable?(letters[1..])

        prefixed(letters)
      end

      def prefixed(letters)
        root = stack(letters[1..]) or return nil
        FULL[letters[0]] + root
      end

      # Letters between one vowel and the next: the suffixes stay full, the
      # longest stack that ends the run carries the new vowel.
      def medial_run(letters)
        return nil unless letters.all? { |letter| FULL.key?(letter) }

        [3, 2, 1].each do |size|
          next if size > letters.length

          head = letters[0...(letters.length - size)]
          last = letters[(letters.length - size)..]
          next unless size == 1 || stackable?(last)

          carrier = stack(last) or next
          return head.map { |letter| FULL[letter] }.join + carrier
        end
        nil
      end

      # Two letters stack when the first is a superscript or the second a
      # subscript; three when a superscript heads a subscripted root, or a
      # subscripted pair takes the wa-zur. The a-chung and the a-chen never
      # stack ("ɣwaṅ" is the prefix ' before the root w).
      def stackable?(letters)
        return false if letters.include?("A") || letters.include?("'")

        case letters.length
        when 2 then SUPERSCRIPTS.include?(letters[0]) || SUBSCRIPTS.include?(letters[1])
        when 3
          (SUPERSCRIPTS.include?(letters[0]) && SUBSCRIPTS.include?(letters[2])) ||
            (SUBSCRIPTS.include?(letters[1]) && letters[2] == "w")
        else false
        end
      end

      def stack(letters)
        return nil unless letters[1..].all? { |letter| SUBJOINED.key?(letter) }

        FULL[letters[0]] + letters[1..].map { |letter| SUBJOINED[letter] }.join
      end
    end
  end
end
