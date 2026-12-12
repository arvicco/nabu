# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Cornish: English Wiktionary's Cornish entries from
    # kaikki.org's wiktextract extraction (the lang_code "kw" split), on the
    # shared WiktionaryKaikki base — the library's first Cornish dictionary:
    # Wiktionary's lemmas (Middle, Late and revived Cornish under one code)
    # with Proto-Brythonic, Proto-Celtic and English etymons.
    #
    # Stored language cor (639-3; the registry anchors kw, cor aliasing
    # there).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Cornish/ — "7,255 distinct words"; 8,121
    # records in the 2026-10-30 extraction (the per-language file, 19,179,200
    # B). Census through the house parser: 8,121 entries / 5,285 reflex rows
    # (5,251 etymon + 34 descendant) / 1 glossless / 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryKw < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-kw",
        name: "Wiktionary Cornish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Cornish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Cornish.jsonl"
      LANG_CODE = "kw"
      DICTIONARY_SLUG = "wiktionary-kw"
      LANGUAGE = "cor"
      TITLE = "Wiktionary — Cornish (kaikki.org extract)"
    end
  end
end
