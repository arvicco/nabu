# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Semitic: English Wiktionary's Proto-Semitic entries from
    # kaikki.org's wiktextract extraction (the lang_code "sem-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Semitic reconstruction shelf:
    # reconstructed headwords with descendant trees into East Semitic (Akkadian)
    # and West Semitic (Aramaic, Hebrew, Arabic, Ge'ez and the rest).
    #
    # Stored language sem-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Semitic/ — no per-language page (404: below
    # kaikki's listing threshold); 279 records in the 2026-10-30 extraction (the
    # sem-pro split of the held raw dump). Dry parse through the house parser:
    # 279 entries / 4675 reflex rows (40 etymon + 4635 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionarySemPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sem-pro",
        name: "Wiktionary Proto-Semitic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Semitic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSemitic.jsonl"
      LANG_CODE = "sem-pro"
      DICTIONARY_SLUG = "wiktionary-sem-pro"
      LANGUAGE = "sem-pro"
      TITLE = "Wiktionary — Proto-Semitic (kaikki.org extract)"
    end
  end
end
