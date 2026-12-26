# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Mon: English Wiktionary's Old Mon entries from
    # kaikki.org's wiktextract extraction (the lang_code "omx" split), on
    # the shared WiktionaryKaikki base — Old Mon words of the inscriptions
    # with Pali and Sanskrit etymons and descendants into Mon.
    #
    # Stored language omx — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20Mon/ — no per-language page (404: below
    # kaikki's listing threshold); 16 records in the 2026-10-30 extraction (the
    # omx split of the held raw dump).
    # Dry parse through the house parser: 16 entries / 14 reflex rows (9
    # etymon + 5 descendant), 1 glossless (loaded), 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryOmx < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-omx",
        name: "Wiktionary Old Mon — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Mon/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldMon.jsonl"
      LANG_CODE = "omx"
      DICTIONARY_SLUG = "wiktionary-omx"
      LANGUAGE = "omx"
      TITLE = "Wiktionary — Old Mon (kaikki.org extract)"
    end
  end
end
