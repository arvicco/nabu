# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Kott: English Wiktionary's Kott entries from kaikki.org's
    # wiktextract extraction (the lang_code "zko" split), on the shared
    # WiktionaryKaikki base — the library's first Kott dictionary rows: an
    # extinct Yeniseian language known from wordlists of 1735–1858.
    #
    # Stored language zko — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Kott/ — no per-language page (below kaikki's
    # listing threshold); 151 records in the 2026-10-30 extraction (the zko
    # split of the held raw dump). Dry parse through the house parser: 151
    # entries / 112 reflex rows (112 etymon + 0 descendant), 1 glossless, 0
    # headwordless skips. Of the records, 10 are form-of only (every sense an
    # inflected-form pointer); the family rule loads them as entries. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryZko < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-zko",
        name: "Wiktionary Kott — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Kott/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Kott.jsonl"
      LANG_CODE = "zko"
      DICTIONARY_SLUG = "wiktionary-zko"
      LANGUAGE = "zko"
      TITLE = "Wiktionary — Kott (kaikki.org extract)"
    end
  end
end
