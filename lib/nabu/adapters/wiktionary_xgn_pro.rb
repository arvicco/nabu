# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Mongolic: English Wiktionary's Proto-Mongolic entries from
    # kaikki.org's wiktextract extraction (the lang_code "xgn-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Mongolic reconstruction shelf:
    # reconstructed headwords with descendant trees into Middle Mongol, Mongolian,
    # Buryat, Daur, East Yugur and Monguor.
    #
    # Stored language xgn-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Mongolic/ — no per-language page (404: below
    # kaikki's listing threshold); 129 records in the 2026-10-30 extraction (the
    # xgn-pro split of the held raw dump). Dry parse through the house parser:
    # 129 entries / 1755 reflex rows (26 etymon + 1729 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryXgnPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xgn-pro",
        name: "Wiktionary Proto-Mongolic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Mongolic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMongolic.jsonl"
      LANG_CODE = "xgn-pro"
      DICTIONARY_SLUG = "wiktionary-xgn-pro"
      LANGUAGE = "xgn-pro"
      TITLE = "Wiktionary — Proto-Mongolic (kaikki.org extract)"
    end
  end
end
