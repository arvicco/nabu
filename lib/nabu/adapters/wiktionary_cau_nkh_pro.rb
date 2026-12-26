# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Nakh: English Wiktionary's Proto-Nakh entries from
    # kaikki.org's wiktextract extraction (the lang_code "cau-nkh-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Nakh reconstruction shelf:
    # reconstructed headwords with descendant trees into Vainakh (Chechen, Ingush)
    # and Bats.
    #
    # Stored language cau-nkh-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Nakh/ — no per-language page (404: below
    # kaikki's listing threshold); 372 records in the 2026-10-30 extraction (the
    # cau-nkh-pro split of the held raw dump). Dry parse through the house parser:
    # 372 entries / 1157 reflex rows (4 etymon + 1153 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryCauNkhPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cau-nkh-pro",
        name: "Wiktionary Proto-Nakh — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Nakh/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoNakh.jsonl"
      LANG_CODE = "cau-nkh-pro"
      DICTIONARY_SLUG = "wiktionary-cau-nkh-pro"
      LANGUAGE = "cau-nkh-pro"
      TITLE = "Wiktionary — Proto-Nakh (kaikki.org extract)"
    end
  end
end
