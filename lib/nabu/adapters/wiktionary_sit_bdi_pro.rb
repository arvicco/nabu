# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Bodish: English Wiktionary's Proto-Bodish entries from
    # kaikki.org's wiktextract extraction (the lang_code "sit-bdi-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Bodish reconstruction shelf:
    # reconstructed headwords with descendant trees into Tibetic, East Bodish and
    # Dakpa–Dzala.
    #
    # Stored language sit-bdi-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Bodish/ — no per-language page (404: below
    # kaikki's listing threshold); 236 records in the 2026-10-30 extraction (the
    # sit-bdi-pro split of the held raw dump). Dry parse through the house parser:
    # 236 entries / 1282 reflex rows (94 etymon + 1188 descendant), 1 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionarySitBdiPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sit-bdi-pro",
        name: "Wiktionary Proto-Bodish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Bodish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoBodish.jsonl"
      LANG_CODE = "sit-bdi-pro"
      DICTIONARY_SLUG = "wiktionary-sit-bdi-pro"
      LANGUAGE = "sit-bdi-pro"
      TITLE = "Wiktionary — Proto-Bodish (kaikki.org extract)"
    end
  end
end
