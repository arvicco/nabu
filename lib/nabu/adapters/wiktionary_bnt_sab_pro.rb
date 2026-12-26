# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Sabaki: English Wiktionary's Proto-Sabaki entries from
    # kaikki.org's wiktextract extraction (the lang_code "bnt-sab-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Sabaki reconstruction shelf:
    # reconstructed headwords with descendant trees into Swahili, the Mijikenda
    # languages and Comorian.
    #
    # Stored language bnt-sab-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Sabaki/ — no per-language page (404: below
    # kaikki's listing threshold); 207 records in the 2026-10-30 extraction (the
    # bnt-sab-pro split of the held raw dump). Dry parse through the house parser:
    # 207 entries / 491 reflex rows (26 etymon + 465 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryBntSabPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-bnt-sab-pro",
        name: "Wiktionary Proto-Sabaki — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Sabaki/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSabaki.jsonl"
      LANG_CODE = "bnt-sab-pro"
      DICTIONARY_SLUG = "wiktionary-bnt-sab-pro"
      LANGUAGE = "bnt-sab-pro"
      TITLE = "Wiktionary — Proto-Sabaki (kaikki.org extract)"
    end
  end
end
