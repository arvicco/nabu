# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Celtic: English Wiktionary's Proto-Celtic entries from
    # kaikki.org's wiktextract extraction (the lang_code "cel-pro" split), on
    # the shared WiktionaryKaikki base — the library's first Proto-Celtic
    # reconstruction shelf: reconstructed headwords with PIE etymons and
    # descendant trees into Proto-Brythonic, Old Irish, Middle Welsh, Irish,
    # Welsh, Scottish Gaelic, Breton, Cornish and Manx — the hub the Celtic
    # shelves' etymon edges point at (1,835 dangling cel-pro edges censused
    # 2026-10-19).
    #
    # Stored language cel-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Celtic/ — "1,588 distinct words";
    # 1,613 records in the 2026-10-30 extraction (the per-language file,
    # 12,096,153 B). Census through the house parser: 1,613 entries / 19,697
    # reflex rows (1,193 etymon + 18,504 descendant) / 0 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryCelPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cel-pro",
        name: "Wiktionary Proto-Celtic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Celtic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoCeltic.jsonl"
      LANG_CODE = "cel-pro"
      DICTIONARY_SLUG = "wiktionary-cel-pro"
      LANGUAGE = "cel-pro"
      TITLE = "Wiktionary — Proto-Celtic (kaikki.org extract)"
    end
  end
end
