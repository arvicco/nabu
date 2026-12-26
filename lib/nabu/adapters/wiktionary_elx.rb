# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Elamite: English Wiktionary's Elamite entries from
    # kaikki.org's wiktextract extraction (the lang_code "elx" split), on
    # the shared WiktionaryKaikki base — Elamite words and names (the
    # language is an isolate; a few Old Persian loans traced).
    #
    # Stored language elx — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Elamite/ — no per-language page (404: below
    # kaikki's listing threshold); 15 records in the 2026-10-30 extraction (the
    # elx split of the held raw dump).
    # Dry parse through the house parser: 15 entries / 16 reflex rows (6
    # etymon + 10 descendant), 0 glossless, 1 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryElx < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-elx",
        name: "Wiktionary Elamite — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Elamite/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Elamite.jsonl"
      LANG_CODE = "elx"
      DICTIONARY_SLUG = "wiktionary-elx"
      LANGUAGE = "elx"
      TITLE = "Wiktionary — Elamite (kaikki.org extract)"
    end
  end
end
