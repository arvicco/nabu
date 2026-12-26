# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Oceanic: English Wiktionary's Proto-Oceanic entries from
    # kaikki.org's wiktextract extraction (the lang_code "poz-oce-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Oceanic reconstruction shelf:
    # reconstructed headwords with descendant trees into Western, Central-Eastern
    # and Admiralty Islands Oceanic.
    #
    # Stored language poz-oce-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Oceanic/ — no per-language page (404: below
    # kaikki's listing threshold); 275 records in the 2026-10-30 extraction (the
    # poz-oce-pro split of the held raw dump). Dry parse through the house parser:
    # 275 entries / 3664 reflex rows (9 etymon + 3655 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryPozOcePro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-oce-pro",
        name: "Wiktionary Proto-Oceanic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Oceanic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoOceanic.jsonl"
      LANG_CODE = "poz-oce-pro"
      DICTIONARY_SLUG = "wiktionary-poz-oce-pro"
      LANGUAGE = "poz-oce-pro"
      TITLE = "Wiktionary — Proto-Oceanic (kaikki.org extract)"
    end
  end
end
