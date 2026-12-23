# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Itelmen: English Wiktionary's Itelmen entries from kaikki.org's
    # wiktextract extraction (the lang_code "itl" split), on the shared
    # WiktionaryKaikki base — the library's first Itelmen dictionary rows: a
    # modern lexicon of the Chukotko-Kamchatkan language of Kamchatka.
    #
    # Stored language itl — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Itelmen/ — no per-language page (below
    # kaikki's listing threshold); 267 records in the 2026-10-30 extraction (the
    # itl split of the held raw dump). Dry parse through the house parser: 267
    # entries / 15 reflex rows (15 etymon + 0 descendant), 0 glossless, 0
    # headwordless skips. Of the records, 6 are form-of only (every sense an
    # inflected-form pointer); the family rule loads them as entries. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryItl < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-itl",
        name: "Wiktionary Itelmen — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Itelmen/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Itelmen.jsonl"
      LANG_CODE = "itl"
      DICTIONARY_SLUG = "wiktionary-itl"
      LANGUAGE = "itl"
      TITLE = "Wiktionary — Itelmen (kaikki.org extract)"
    end
  end
end
