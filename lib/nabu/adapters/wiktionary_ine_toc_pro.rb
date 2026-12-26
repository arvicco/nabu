# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Tocharian: English Wiktionary's Proto-Tocharian entries from
    # kaikki.org's wiktextract extraction (the lang_code "ine-toc-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Tocharian reconstruction shelf:
    # reconstructed headwords with descendant trees into Tocharian A and Tocharian
    # B.
    #
    # Stored language ine-toc-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Tocharian/ — no per-language page (404: below
    # kaikki's listing threshold); 141 records in the 2026-10-30 extraction (the
    # ine-toc-pro split of the held raw dump). Dry parse through the house parser:
    # 141 entries / 378 reflex rows (124 etymon + 254 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryIneTocPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ine-toc-pro",
        name: "Wiktionary Proto-Tocharian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Tocharian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoTocharian.jsonl"
      LANG_CODE = "ine-toc-pro"
      DICTIONARY_SLUG = "wiktionary-ine-toc-pro"
      LANGUAGE = "ine-toc-pro"
      TITLE = "Wiktionary — Proto-Tocharian (kaikki.org extract)"
    end
  end
end
