# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Kartvelian: English Wiktionary's Proto-Kartvelian entries from
    # kaikki.org's wiktextract extraction (the lang_code "ccs-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Kartvelian reconstruction shelf:
    # reconstructed headwords with descendant trees into Proto-Georgian-Zan and
    # Svan.
    #
    # Stored language ccs-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Kartvelian/ — no per-language page (404: below
    # kaikki's listing threshold); 258 records in the 2026-10-30 extraction (the
    # ccs-pro split of the held raw dump). Dry parse through the house parser:
    # 258 entries / 2220 reflex rows (8 etymon + 2212 descendant), 1 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryCcsPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ccs-pro",
        name: "Wiktionary Proto-Kartvelian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Kartvelian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoKartvelian.jsonl"
      LANG_CODE = "ccs-pro"
      DICTIONARY_SLUG = "wiktionary-ccs-pro"
      LANGUAGE = "ccs-pro"
      TITLE = "Wiktionary — Proto-Kartvelian (kaikki.org extract)"
    end
  end
end
