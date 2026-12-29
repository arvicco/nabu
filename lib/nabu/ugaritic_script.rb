# frozen_string_literal: true

module Nabu
  # The Ugaritic alphabet (Unicode block U+10380–U+1039F) → the
  # transliteration the Copenhagen Ugarit Corpus holds its text in. The
  # values are the corpus's own: every sign slot of CUC tf/0.4.0 carries
  # both the transliteration (sign.tf) and the cuneiform (usign.tf), and
  # each of the thirty letters has one value there — the three alephs
  # written a, i, u, ʿ for the ain, ś for the supplementary sibilant; the
  # word divider 𐎟 stands between words.
  #
  # QUERY-SIDE ONLY: search, concord and define read a word typed in the
  # alphabet through it (the corpus is held in transliteration). Nothing
  # in the index passes through here. Characters outside the block pass
  # through unchanged.
  module UgariticScript
    # const: the Unicode letter → its CUC transliteration (a script fact)
    LETTERS = {
      "𐎀" => "a", "𐎁" => "b", "𐎂" => "g", "𐎃" => "ḫ", "𐎄" => "d", "𐎅" => "h",
      "𐎆" => "w", "𐎇" => "z", "𐎈" => "ḥ", "𐎉" => "ṭ", "𐎊" => "y", "𐎋" => "k",
      "𐎌" => "š", "𐎍" => "l", "𐎎" => "m", "𐎏" => "ḏ", "𐎐" => "n", "𐎑" => "ẓ",
      "𐎒" => "s", "𐎓" => "ʿ", "𐎔" => "p", "𐎕" => "ṣ", "𐎖" => "q", "𐎗" => "r",
      "𐎘" => "ṯ", "𐎙" => "ġ", "𐎚" => "t", "𐎛" => "i", "𐎜" => "u", "𐎝" => "ś"
    }.freeze
    DIVIDER = "𐎟"
    BLOCK = /[\u{10380}-\u{1039F}]/
    # The language the alphabet writes.
    LANGUAGE = "uga"

    module_function

    def script?(text) = text.to_s.match?(BLOCK)

    # +text+ with every letter of the alphabet transliterated and the
    # divider read as a space.
    def to_latin(text)
      text.to_s.gsub(BLOCK) { |char| char == DIVIDER ? " " : LETTERS.fetch(char, char) }
               .gsub(/ {2,}/, " ").strip
    end

    # The query read in transliteration, or nil when it holds no letter
    # of the alphabet.
    def reading(query)
      script?(query) ? to_latin(query) : nil
    end

    # The line a reader command prints when it read +typed+ as +latin+.
    def note(typed, latin)
      "#{typed} read as #{latin} (typed in the Ugaritic alphabet; the texts are held in transliteration)"
    end
  end
end
