# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Malayic: English Wiktionary's Proto-Malayic entries from
    # kaikki.org's wiktextract extraction (the lang_code "poz-mly-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Malayic reconstruction shelf:
    # reconstructed headwords with descendant trees into Malay, Iban and the other
    # Malayic languages (Urak Lawoi', Banjarese).
    #
    # Stored language poz-mly-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Malayic/ — no per-language page (404: below
    # kaikki's listing threshold); 298 records in the 2026-10-30 extraction (the
    # poz-mly-pro split of the held raw dump). Dry parse through the house parser:
    # 298 entries / 2539 reflex rows (69 etymon + 2470 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryPozMlyPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-mly-pro",
        name: "Wiktionary Proto-Malayic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Malayic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMalayic.jsonl"
      LANG_CODE = "poz-mly-pro"
      DICTIONARY_SLUG = "wiktionary-poz-mly-pro"
      LANGUAGE = "poz-mly-pro"
      TITLE = "Wiktionary — Proto-Malayic (kaikki.org extract)"
    end
  end
end
