# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Khotanese: English Wiktionary's Khotanese entries from kaikki.org's
    # wiktextract extraction (the lang_code "kho" split), on the shared
    # WiktionaryKaikki base — the library's first Khotanese dictionary rows:
    # transliterated lemmas with descendant trees into Tocharian and Old Uyghur.
    #
    # Stored language kho — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Khotanese/ — no per-language page (below
    # kaikki's listing threshold); 29 records in the 2026-10-30 extraction (the kho
    # split of the held raw dump). Dry parse through the house parser: 29 entries /
    # 16 reflex rows (7 etymon + 9 descendant), 1 glossless, 0 headwordless skips.
    # Of the records, 1 is form-of only (every sense an inflected-form pointer); the
    # family rule loads it as an entry. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryKho < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-kho",
        name: "Wiktionary Khotanese — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Khotanese/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Khotanese.jsonl"
      LANG_CODE = "kho"
      DICTIONARY_SLUG = "wiktionary-kho"
      LANGUAGE = "kho"
      TITLE = "Wiktionary — Khotanese (kaikki.org extract)"
    end
  end
end
