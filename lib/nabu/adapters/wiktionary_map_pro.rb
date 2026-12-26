# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Austronesian: English Wiktionary's Proto-Austronesian entries from
    # kaikki.org's wiktextract extraction (the lang_code "map-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Austronesian reconstruction shelf:
    # reconstructed headwords with descendant trees into Proto-Malayo-Polynesian
    # and the Formosan languages (East Formosan, Paiwan, Northern Formosan,
    # Puyuma).
    #
    # Stored language map-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Austronesian/ — no per-language page (404: below
    # kaikki's listing threshold); 363 records in the 2026-10-30 extraction (the
    # map-pro split of the held raw dump). Dry parse through the house parser:
    # 363 entries / 2328 reflex rows (0 etymon + 2328 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryMapPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-map-pro",
        name: "Wiktionary Proto-Austronesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Austronesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoAustronesian.jsonl"
      LANG_CODE = "map-pro"
      DICTIONARY_SLUG = "wiktionary-map-pro"
      LANGUAGE = "map-pro"
      TITLE = "Wiktionary — Proto-Austronesian (kaikki.org extract)"
    end
  end
end
