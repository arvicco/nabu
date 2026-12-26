# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Athabaskan: English Wiktionary's Proto-Athabaskan entries from
    # kaikki.org's wiktextract extraction (the lang_code "ath-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Athabaskan reconstruction shelf:
    # reconstructed headwords with descendant trees into Northern, Southern
    # (Apachean) and Pacific Coast Athabaskan.
    #
    # Stored language ath-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Athabaskan/ — no per-language page (404: below
    # kaikki's listing threshold); 308 records in the 2026-10-30 extraction (the
    # ath-pro split of the held raw dump). Dry parse through the house parser:
    # 308 entries / 3230 reflex rows (17 etymon + 3213 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryAthPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ath-pro",
        name: "Wiktionary Proto-Athabaskan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Athabaskan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoAthabaskan.jsonl"
      LANG_CODE = "ath-pro"
      DICTIONARY_SLUG = "wiktionary-ath-pro"
      LANGUAGE = "ath-pro"
      TITLE = "Wiktionary — Proto-Athabaskan (kaikki.org extract)"
    end
  end
end
