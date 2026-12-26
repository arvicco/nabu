# frozen_string_literal: true

module Nabu
  # Tamil script → ISO 15919 romanization, the convention the TAMILEX
  # lexicon (Universität Hamburg) prints its headwords in: ṉ for the
  # alveolar ன beside n for ந, ṟ for ற, ḻ for ழ, ḷ for ள, c for ச, ē/ō for
  # the long mid vowels, ḵ for the āytam ஃ. In this direction Tamil script
  # is unambiguous: every letter and vowel sign has one value, a consonant
  # with neither vowel sign nor virāma carries the inherent a.
  #
  # QUERY-SIDE ONLY: `define` uses it to reach a romanized shelf with a
  # word typed in Tamil script (Query::Define). Nothing in the index passes
  # through here, so no stored search form changes. Characters outside the
  # Tamil block pass through unchanged.
  module Taml
    INDEPENDENT_VOWELS = {
      "அ" => "a", "ஆ" => "ā", "இ" => "i", "ஈ" => "ī", "உ" => "u", "ஊ" => "ū",
      "எ" => "e", "ஏ" => "ē", "ஐ" => "ai", "ஒ" => "o", "ஓ" => "ō", "ஔ" => "au"
    }.freeze

    CONSONANTS = {
      "க" => "k", "ங" => "ṅ", "ச" => "c", "ஞ" => "ñ", "ட" => "ṭ", "ண" => "ṇ",
      "த" => "t", "ந" => "n", "ப" => "p", "ம" => "m", "ய" => "y", "ர" => "r",
      "ல" => "l", "வ" => "v", "ழ" => "ḻ", "ள" => "ḷ", "ற" => "ṟ", "ன" => "ṉ",
      # Grantha letters (Sanskrit loans)
      "ஜ" => "j", "ஷ" => "ṣ", "ஸ" => "s", "ஹ" => "h", "ஶ" => "ś"
    }.freeze

    # Dependent vowel signs. The two-part signs are also read in their
    # decomposed spelling (ெ + ா, ே + ா, ெ + ௗ) — #to_iso15919 composes
    # them first.
    VOWEL_SIGNS = {
      "ா" => "ā", "ி" => "i", "ீ" => "ī", "ு" => "u", "ூ" => "ū",
      "ெ" => "e", "ே" => "ē", "ை" => "ai",
      "ொ" => "o", "ோ" => "ō", "ௌ" => "au"
    }.freeze

    VIRAMA = "்"
    AYTAM = "ஃ"
    TAMIL = /\p{Tamil}/
    COMPOSE = { "ொ" => "ொ", "ோ" => "ோ", "ௌ" => "ௌ" }.freeze

    module_function

    # Whether +text+ carries any Tamil-script character.
    def tamil?(text) = text.to_s.match?(TAMIL)

    def to_iso15919(text)
      chars = text.to_s.gsub(Regexp.union(COMPOSE.keys), COMPOSE).chars
      out = +""
      chars.each_with_index do |char, index|
        if (consonant = CONSONANTS[char])
          out << consonant
          following = chars[index + 1]
          out << "a" unless following == VIRAMA || VOWEL_SIGNS.key?(following)
        elsif (vowel = VOWEL_SIGNS[char] || INDEPENDENT_VOWELS[char])
          out << vowel
        elsif char == AYTAM
          out << "ḵ"
        elsif char != VIRAMA
          out << char
        end
      end
      out
    end
  end
end
