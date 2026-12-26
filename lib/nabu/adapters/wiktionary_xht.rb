# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Hattic: English Wiktionary's Hattic entries from
    # kaikki.org's wiktextract extraction (the lang_code "xht" split), on
    # the shared WiktionaryKaikki base — Hattic words of the bilingual
    # Hittite ritual texts, without etymons (the language is an isolate).
    #
    # Stored language xht — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Hattic/ — no per-language page (404: below
    # kaikki's listing threshold); 6 records in the 2026-10-30 extraction (the
    # xht split of the held raw dump).
    # Dry parse through the house parser: 6 entries / 0 reflex rows (0
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXht < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xht",
        name: "Wiktionary Hattic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Hattic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Hattic.jsonl"
      LANG_CODE = "xht"
      DICTIONARY_SLUG = "wiktionary-xht"
      LANGUAGE = "xht"
      TITLE = "Wiktionary — Hattic (kaikki.org extract)"
    end
  end
end
