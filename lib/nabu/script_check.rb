# frozen_string_literal: true

module Nabu
  # The surface-script byte check (P61, D60-b's machine half): classify
  # held text by Unicode script property and name the dominant writing
  # system as a registry script tag (lowercased ISO 15924). The ~script
  # axis claims the script of the text AS HELD — which makes every claim
  # checkable against the bytes; this module is the checker, shared by the
  # layer-suggest census (P61-2) and the script_surface_mismatch health
  # invariant (P61-4).
  #
  # The tag set mirrors the registry's global scripts table where Ruby's
  # regex engine names the property; a text dominated by none of them
  # (punctuation-only, digits) classifies nil — honest, never guessed.
  # P86-2: the mirror claim is now ENFORCED — test/script_check_test.rb is
  # the drift guard (registry tags = PROPERTIES ∪ UNMIRRORED, no ghosts), so
  # a nabu-lects script mint without a row here turns the suite red.
  module ScriptCheck
    PROPERTIES = {
      "latn" => /\p{Latin}/,
      "grek" => /\p{Greek}/,
      "ogam" => /\p{Ogham}/,
      "deva" => /\p{Devanagari}/,
      "ital" => /\p{Old_Italic}/,
      "egyp" => /\p{Egyptian_Hieroglyphs}/,
      "hebr" => /\p{Hebrew}/,
      "arab" => /\p{Arabic}/,
      "syrc" => /\p{Syriac}/,
      "copt" => /\p{Coptic}/,
      "cyrl" => /\p{Cyrillic}/,
      "glag" => /\p{Glagolitic}/,
      "armn" => /\p{Armenian}/,
      "hant" => /\p{Han}/,
      "runr" => /\p{Runic}/,
      "goth" => /\p{Gothic}/,
      "xsux" => /\p{Cuneiform}/,
      "phnx" => /\p{Phoenician}/,
      "tibt" => /\p{Tibetan}/,
      "ethi" => /\p{Ethiopic}/,
      "hang" => /\p{Hangul}/,
      "avst" => /\p{Avestan}/,
      "ugar" => /\p{Ugaritic}/,
      "xpeo" => /\p{Old_Persian}/,
      "mymr" => /\p{Myanmar}/,
      "guru" => /\p{Gurmukhi}/,
      "bali" => /\p{Balinese}/,
      "java" => /\p{Javanese}/,
      "rjng" => /\p{Rejang}/,
      "sund" => /\p{Sundanese}/,
      "lina" => /\p{Linear_A}/,
      "linb" => /\p{Linear_B}/,
      "cprt" => /\p{Cypriot}/,
      "sinh" => /\p{Sinhala}/,
      "mong" => /\p{Mongolian}/,
      "tang" => /\p{Tangut}/,
      "cher" => /\p{Cherokee}/
    }.freeze

    # Registry scripts a byte check CANNOT mirror, with the reason stated —
    # the drift guard accepts a tag here instead of a PROPERTIES row, so the
    # gap is a documented decision, never an oversight.
    UNMIRRORED = {
      "egyd" => "Egyptian Demotic has no Unicode encoding — held surfaces are " \
                "transliteration (latn) or hieroglyphic; the ~egyd claim is an " \
                "artifact-script fact, not a byte-checkable surface",
      "jpan" => "a COMPOSITE surface (Han + Hiragana + Katakana): its Han " \
                "characters byte-classify as hant, and the kana scripts are not " \
                "separate registry claims — a ~jpan surface is asserted at the " \
                "collection grain, not per byte",
      "hani" => "the generic Han code for Nôm and Sawndip: the same CJK Unified " \
                "characters byte-classify as hant, so a second \\p{Han} row would " \
                "double-count — a ~hani surface is asserted at the collection grain",
      "roro" => "Rongorongo has no Unicode encoding (the undecipherment stalls every " \
                "proposal) — the held surface is Barthel-system numeric transliteration " \
                "(latn numerals and punctuation); the ~roro claim is an artifact-script " \
                "fact, not a byte-checkable surface"
    }.freeze

    # {tag => char count} over +text+, script-bearing characters only.
    def self.classify(text)
      tally = Hash.new(0)
      text.each_char do |char|
        PROPERTIES.each do |tag, property|
          if property.match?(char)
            tally[tag] += 1
            break
          end
        end
      end
      tally
    end

    # Every script-bearing character as one character class; per tag, a
    # text made of that script and script-neutral characters only (Common,
    # Inherited — no character of those is script-bearing here).
    PROPERTY_NAMES = PROPERTIES.transform_values(&:source).freeze
    ANY_SCRIPT = Regexp.new("[#{PROPERTY_NAMES.values.join}]")
    PURE = PROPERTY_NAMES.transform_values { |name| Regexp.new("\\A[#{name}\\p{Common}\\p{Inherited}]*\\z") }.freeze
    # A script-bearing character's tag, remembered per character.
    TAG_OF = Hash.new { |memo, char| memo[char] = PROPERTIES.find { |_, property| property.match?(char) }.first }

    # The dominant tag of ONE text — always dominant([text]).first, tens
    # of times faster: the first script-bearing character names a tag;
    # when nothing but that script and neutral characters follows, it is
    # the only one; otherwise the script-bearing characters are tallied in
    # order of appearance (so a tie resolves as dominant's does).
    def self.dominant_tag(text)
      first = ANY_SCRIPT.match(text)
      return nil unless first

      tag = TAG_OF[first[0]]
      return tag if PURE.fetch(tag).match?(text)

      tally = Hash.new(0)
      text.scan(ANY_SCRIPT) { |char| tally[TAG_OF[char]] += 1 }
      tally.max_by { |_, count| count }.first
    end

    # [dominant tag, share 0.0..1.0] across +texts+, or [nil, 0.0] when no
    # script-bearing character appears.
    def self.dominant(texts)
      tally = Hash.new(0)
      texts.each { |text| classify(text.to_s).each { |tag, n| tally[tag] += n } }
      total = tally.values.sum
      return [nil, 0.0] if total.zero?

      tag, count = tally.max_by { |_, n| n }
      [tag, count.fdiv(total)]
    end
  end
end
