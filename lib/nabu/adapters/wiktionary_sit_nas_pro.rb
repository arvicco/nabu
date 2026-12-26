# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Naish: English Wiktionary's Proto-Naish entries from
    # kaikki.org's wiktextract extraction (the lang_code "sit-nas-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Naish reconstruction shelf:
    # reconstructed headwords with descendant trees into Naxi, Narua (Mosuo) and
    # Laze.
    #
    # Stored language sit-nas-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Naish/ — no per-language page (404: below
    # kaikki's listing threshold); 378 records in the 2026-10-30 extraction (the
    # sit-nas-pro split of the held raw dump). Dry parse through the house parser:
    # 378 entries / 882 reflex rows (121 etymon + 761 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionarySitNasPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sit-nas-pro",
        name: "Wiktionary Proto-Naish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Naish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoNaish.jsonl"
      LANG_CODE = "sit-nas-pro"
      DICTIONARY_SLUG = "wiktionary-sit-nas-pro"
      LANGUAGE = "sit-nas-pro"
      TITLE = "Wiktionary — Proto-Naish (kaikki.org extract)"
    end
  end
end
