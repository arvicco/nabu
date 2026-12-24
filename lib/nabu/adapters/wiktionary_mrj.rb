# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Western Mari: English Wiktionary's Western Mari entries from
    # kaikki.org's wiktextract extraction (the lang_code "mrj" split), on the shared
    # WiktionaryKaikki base — the library's first Hill (Western) Mari dictionary:
    # lemmas with Proto-Mari and Proto-Uralic etymons.
    #
    # Stored language mrj — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Western%20Mari/ — no per-language page (below
    # kaikki's listing threshold); 189 records in the 2026-10-30 extraction (the mrj
    # split of the held raw dump). Dry parse through the house parser: 189 entries /
    # 197 reflex rows (197 etymon + 0 descendant), 0 glossless, 0 headwordless
    # skips. Of the records, 1 is form-of only (every sense an inflected-form
    # pointer); the family rule loads it as an entry. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryMrj < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mrj",
        name: "Wiktionary Western Mari — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Western%20Mari/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-WesternMari.jsonl"
      LANG_CODE = "mrj"
      DICTIONARY_SLUG = "wiktionary-mrj"
      LANGUAGE = "mrj"
      TITLE = "Wiktionary — Western Mari (kaikki.org extract)"
    end
  end
end
