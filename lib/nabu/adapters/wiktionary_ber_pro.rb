# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Berber: English Wiktionary's Proto-Berber entries from
    # kaikki.org's wiktextract extraction (the lang_code "ber-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Berber reconstruction shelf:
    # reconstructed headwords with descendant trees into Northern, Eastern and
    # Western Berber and Tuareg.
    #
    # Stored language ber-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Berber/ — no per-language page (404: below
    # kaikki's listing threshold); 221 records in the 2026-10-30 extraction (the
    # ber-pro split of the held raw dump). Dry parse through the house parser:
    # 221 entries / 2878 reflex rows (13 etymon + 2865 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryBerPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ber-pro",
        name: "Wiktionary Proto-Berber — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Berber/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoBerber.jsonl"
      LANG_CODE = "ber-pro"
      DICTIONARY_SLUG = "wiktionary-ber-pro"
      LANGUAGE = "ber-pro"
      TITLE = "Wiktionary — Proto-Berber (kaikki.org extract)"
    end
  end
end
