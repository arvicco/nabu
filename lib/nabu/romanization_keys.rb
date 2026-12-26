# frozen_string_literal: true

require_relative "normalize"

module Nabu
  # The comparison keys of a headword's romanization (the "romanization"
  # key scheme of config/facet_map.yml): how a word typed in Latin letters
  # reaches a dictionary headword written in another script when the
  # dictionary itself gives the romanization (Wiktionary's `forms` tagged
  # "romanization": ματαρ → matar, 𐦳𐦣𐦫𐦡 → qore). One module, both sides:
  # Store::EntryFacetBuilder mints the keys, Query::Define probes them.
  #
  # - strict: the generic search fold (NFC, lower case, combining marks
  #   stripped) — the first of Normalize.query_forms, so the word as typed
  #   meets it whether or not it carries the diacritics (víśva ≡ visva).
  # - loose: the strict key with everything but letters and digits taken
  #   out, the glottal-stop and modifier letters included (ʔanā ≡ ana,
  #   myeong'il ≡ myeongil) — the fallback tier, probed only when no
  #   strict key answers.
  module RomanizationKeys
    # Letters that write a glottal or pharyngeal onset or a tone/stress
    # mark rather than a sound a Latin typist spells: the modifier letters
    # (\p{Lm}: ʼ ʻ ʾ ʿ ˀ …) and the IPA letters ʔ ʕ.
    LOOSE_DROP = /[^\p{L}\p{N}]|\p{Lm}|[ʔʕ]/

    # == The letters' names — a second key where the script's own letter
    #    names state each letter's value
    #
    # Unicode names the letters of some alphabets by their traditional
    # value (LYDIAN LETTER B, LYCIAN LETTER X), and scholars transliterate
    # by those values beside the dictionary's own convention (Wiktionary's
    # Lydian 𐤡𐤦𐤭𐤠 is pira; by the letter names it is bira). Covered: the
    # scripts whose EVERY letter name is such a value — Lydian
    # (U+10920–10939) and Lycian (U+10280–1029C). Not covered: Carian
    # (names carry sign numbers and variant digits — C-18, G2, UUU — not
    # values), Old Italic (letter names, BE KE EL, not values), Phoenician
    # (Semitic letter names, ALF BET), the syllabaries (Meroitic, Old
    # Persian, Cypriot: syllable values need a reading, not a name), and
    # Greek (its own romanization convention rules).
    #
    # Read off the names by one rule: a one-letter name is its value; a
    # doubled name (SS TT NN MM KK) and Lycian BH read as the base letter;
    # the nasal vowels AN EN read a e; Lydian LY reads l; Lycian TH stays th.
    LETTER_VALUES = {
      # Lydian
      "𐤠" => "a", "𐤡" => "b", "𐤢" => "g", "𐤣" => "d", "𐤤" => "e", "𐤥" => "v", "𐤦" => "i",
      "𐤧" => "y", "𐤨" => "k", "𐤩" => "l", "𐤪" => "m", "𐤫" => "n", "𐤬" => "o", "𐤭" => "r",
      "𐤮" => "s", "𐤯" => "t", "𐤰" => "u", "𐤱" => "f", "𐤲" => "q", "𐤳" => "s", "𐤴" => "t",
      "𐤵" => "a", "𐤶" => "e", "𐤷" => "l", "𐤸" => "n", "𐤹" => "c",
      # Lycian
      "𐊀" => "a", "𐊁" => "e", "𐊂" => "b", "𐊃" => "b", "𐊄" => "g", "𐊅" => "d", "𐊆" => "i",
      "𐊇" => "w", "𐊈" => "z", "𐊉" => "th", "𐊊" => "j", "𐊋" => "k", "𐊌" => "q", "𐊍" => "l",
      "𐊎" => "m", "𐊏" => "n", "𐊐" => "m", "𐊑" => "n", "𐊒" => "u", "𐊓" => "p", "𐊔" => "k",
      "𐊕" => "r", "𐊖" => "s", "𐊗" => "t", "𐊘" => "t", "𐊙" => "a", "𐊚" => "e", "𐊛" => "h",
      "𐊜" => "x"
    }.freeze

    module_function

    def strict(text) = Normalize.fold_diacritics(Normalize.nfc(text.to_s).downcase).strip

    def loose(text) = strict(text).gsub(LOOSE_DROP, "")

    # +text+ spelled by its letters' names (LETTER_VALUES), or nil unless
    # every letter of it is a covered letter; signs that are not letters
    # (a hyphen, the Lydian triangular mark) pass through.
    def letter_names(text)
      chars = Normalize.nfc(text.to_s).chars
      letters = chars.grep(/\p{L}/)
      return nil if letters.empty? || !letters.all? { |char| LETTER_VALUES.key?(char) }

      chars.map { |char| LETTER_VALUES.fetch(char, char) }.join
    end

    # [[strict, loose]] for one romanization value ([] when it folds to
    # nothing) — the EntryFacetBuilder key-scheme shape.
    def keys(value)
      key = strict(value)
      key.empty? ? [] : [[key, loose(value)]]
    end
  end
end
