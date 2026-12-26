# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Tupi-Guarani: English Wiktionary's Proto-Tupi-Guarani entries from
    # kaikki.org's wiktextract extraction (the lang_code "tup-gua-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Tupi-Guarani reconstruction shelf:
    # reconstructed headwords with descendant trees into Old Tupi, Guarani and the
    # other Tupi-Guarani languages (Guarayu, Guajajára, Urubú-Kaapor, Mbyá).
    #
    # Stored language tup-gua-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Tupi-Guarani/ — no per-language page (404: below
    # kaikki's listing threshold); 191 records in the 2026-10-30 extraction (the
    # tup-gua-pro split of the held raw dump). Dry parse through the house parser:
    # 191 entries / 2500 reflex rows (8 etymon + 2492 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryTupGuaPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-tup-gua-pro",
        name: "Wiktionary Proto-Tupi-Guarani — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Tupi-Guarani/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoTupiGuarani.jsonl"
      LANG_CODE = "tup-gua-pro"
      DICTIONARY_SLUG = "wiktionary-tup-gua-pro"
      LANGUAGE = "tup-gua-pro"
      TITLE = "Wiktionary — Proto-Tupi-Guarani (kaikki.org extract)"
    end
  end
end
