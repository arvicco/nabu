# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Classical Nahuatl: English Wiktionary's Classical Nahuatl
    # entries from kaikki.org's wiktextract extraction (the lang_code "nci"
    # split), on the shared WiktionaryKaikki base — the library's first
    # Classical Nahuatl dictionary — the first lexicon layer for the Americas
    # desk's Nahuatl: lemmas with Proto-Nahuan, Proto-Uto-Aztecan and Spanish
    # etymons.
    #
    # Stored language nci (639-3).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Classical%20Nahuatl/ — "4,651 distinct
    # words"; 4,697 records in the 2026-10-30 extraction (the per-language
    # file, 7,107,606 B). Census through the house parser: 4,697 entries / 855
    # reflex rows (277 etymon + 578 descendant) / 4 glossless / 0 headwordless
    # skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryNci < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-nci",
        name: "Wiktionary Classical Nahuatl — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Classical%20Nahuatl/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ClassicalNahuatl.jsonl"
      LANG_CODE = "nci"
      DICTIONARY_SLUG = "wiktionary-nci"
      LANGUAGE = "nci"
      TITLE = "Wiktionary — Classical Nahuatl (kaikki.org extract)"
    end
  end
end
