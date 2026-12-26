# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Tungusic: English Wiktionary's Proto-Tungusic entries from
    # kaikki.org's wiktextract extraction (the lang_code "tuw-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Tungusic reconstruction shelf:
    # reconstructed headwords with descendant trees into the Tungusic languages,
    # Jurchen and Manchu among them.
    #
    # Stored language tuw-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Tungusic/ — no per-language page (404: below
    # kaikki's listing threshold); 326 records in the 2026-10-30 extraction (the
    # tuw-pro split of the held raw dump). Dry parse through the house parser:
    # 326 entries / 3203 reflex rows (28 etymon + 3175 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryTuwPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-tuw-pro",
        name: "Wiktionary Proto-Tungusic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Tungusic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoTungusic.jsonl"
      LANG_CODE = "tuw-pro"
      DICTIONARY_SLUG = "wiktionary-tuw-pro"
      LANGUAGE = "tuw-pro"
      TITLE = "Wiktionary — Proto-Tungusic (kaikki.org extract)"
    end
  end
end
