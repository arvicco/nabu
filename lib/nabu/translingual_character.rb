# frozen_string_literal: true

require_relative "normalize"

module Nabu
  # The fields a Translingual character entry of English Wiktionary states
  # about its sign, read from the entry's own wording (the wiktionary-mul
  # shelf; wiktextract records). English Wiktionary writes these entries in
  # a small set of house phrasings, and a field is read only where one of
  # them is present — the definition itself always stays on the card
  # verbatim, so a phrasing not read here loses nothing:
  #
  # - letter_name: "with the reconstructed name *fehu (“cattle”)" (runes),
  #   "(called þorn)" / "called æsċ" (the rune rows by tradition),
  #   "bearing the letter name ve" (Old Italic);
  # - letter_value: "representing /ɸ/ or /f/" / "Represents /r/" (the
  #   first sound run after the verb), "corresponding to the Latin letter
  #   B" (ogham), "equivalent to the letter F of the Roman alphabet",
  #   "transliterated ⟨f⟩ or ⟨v⟩";
  # - descent: the etymology paragraph verbatim ("Probably from the
  #   Etruscan 𐌅 (v), from the Phoenician character waw …").
  #
  # Each field is a list in the order the wording gives it, repeats once;
  # an absent field is absent (never an empty list, never a guess).
  module TranslingualCharacter
    NAME_PATTERNS = [
      /reconstructed name (\*[^\s,;.()]+(?: \(“[^”]+”\))?)/,
      /\bcalled ([^,;.()“]+?(?: \(“[^”]+”\))?)(?=\s*[,;.()]|\s+(?:in|and|representing|with)\b|\z)/,
      /\bletter name ([^\s,;.()]+)/
    ].freeze

    VALUE_PATTERNS = [
      %r{\b[Rr]epresent(?:s|ing)\b[^.;/]*?(/[^/\s][^/]*/(?:,? or /[^/]+/)*)},
      /\bcorresponding to the ((?:[Ll]atin )?letter [^\s,;.()]+)/,
      /\bequivalent to the ((?:[Ll]atin )?letter [^\s,;]+?(?: \([^)]*\))?(?: of the \p{L}+ alphabet)?)(?=[\s,;.]|\z)/,
      /\btransliterated (⟨[^⟩]+⟩(?:,? (?:or )?⟨[^⟩]+⟩)*)/
    ].freeze

    HAN = /\A\p{Han}/

    module_function

    # { "letter_name" => [...], "letter_value" => [...], "descent" => [...] }
    # for one wiktextract record, keys present only where stated.
    # A Han character's definition is its meaning, never a letter's name
    # or value ("generally called the animals …"): only its descent is read.
    def annotations(record)
      out = {}
      unless record["word"].to_s.match?(HAN)
        text = definition_text(record)
        names = scan(text, NAME_PATTERNS)
        out["letter_name"] = names unless names.empty?
        values = scan(text, VALUE_PATTERNS)
        out["letter_value"] = values unless values.empty?
      end
      descent = Normalize.nfc(record["etymology_text"].to_s.gsub(/\s+/, " ").strip)
      out["descent"] = [descent] unless descent.empty?
      out
    end

    # Every sense's gloss path, once each, as one run of text.
    def definition_text(record)
      glosses = Array(record["senses"]).flat_map { |sense| Array(sense.is_a?(Hash) ? sense["glosses"] : nil) }
      Normalize.nfc(glosses.map { |gloss| gloss.to_s.gsub(/\s+/, " ").strip }.uniq.join(" "))
    end

    # The captures of +patterns+ in +text+, in the order the text gives
    # them, each once.
    def scan(text, patterns)
      found = patterns.flat_map do |pattern|
        matches = []
        text.scan(pattern) { matches << [Regexp.last_match.begin(1), Regexp.last_match(1).strip] }
        matches
      end
      found.sort_by(&:first).map(&:last).reject(&:empty?).uniq
    end
  end
end
