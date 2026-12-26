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

    module_function

    def strict(text) = Normalize.fold_diacritics(Normalize.nfc(text.to_s).downcase).strip

    def loose(text) = strict(text).gsub(LOOSE_DROP, "")

    # [[strict, loose]] for one romanization value ([] when it folds to
    # nothing) — the EntryFacetBuilder key-scheme shape.
    def keys(value)
      key = strict(value)
      key.empty? ? [] : [[key, loose(value)]]
    end
  end
end
