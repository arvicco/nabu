# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Haida: English Wiktionary's Haida entries from kaikki.org's
    # wiktextract extraction (the lang_code "hai" split), on the shared
    # WiktionaryKaikki base — the library's first Haida dictionary rows: a
    # modern lexicon of the isolate of Haida Gwaii.
    #
    # Stored language hai — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Haida/ — no per-language page (below
    # kaikki's listing threshold); 204 records in the 2026-10-30 extraction (the
    # hai split of the held raw dump). Dry parse through the house parser: 204
    # entries / 15 reflex rows (14 etymon + 1 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryHai < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-hai",
        name: "Wiktionary Haida — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Haida/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Haida.jsonl"
      LANG_CODE = "hai"
      DICTIONARY_SLUG = "wiktionary-hai"
      LANGUAGE = "hai"
      TITLE = "Wiktionary — Haida (kaikki.org extract)"
    end
  end
end
