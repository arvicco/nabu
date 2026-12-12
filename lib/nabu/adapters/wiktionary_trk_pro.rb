# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Turkic: English Wiktionary's Proto-Turkic entries from
    # kaikki.org's wiktextract extraction (the lang_code "trk-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Turkic reconstruction shelf:
    # reconstructed headwords with descendant trees into Turkish, Ottoman
    # Turkish, Azerbaijani, Altai, Kazakh, Chuvash and the other Turkic
    # languages (30,927 descendant rows) — the hub the Turkic shelves' etymon
    # edges point at.
    #
    # Stored language trk-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Turkic/ — "1,070 distinct words";
    # 1,151 records in the 2026-10-30 extraction (the per-language file,
    # 7,734,484 B). Census through the house parser: 1,151 entries / 30,994
    # reflex rows (67 etymon + 30,927 descendant) / 0 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryTrkPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-trk-pro",
        name: "Wiktionary Proto-Turkic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Turkic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoTurkic.jsonl"
      LANG_CODE = "trk-pro"
      DICTIONARY_SLUG = "wiktionary-trk-pro"
      LANGUAGE = "trk-pro"
      TITLE = "Wiktionary — Proto-Turkic (kaikki.org extract)"
    end
  end
end
