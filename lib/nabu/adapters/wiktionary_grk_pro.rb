# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Hellenic: English Wiktionary's Proto-Hellenic entries from
    # kaikki.org's wiktextract extraction (the lang_code "grk-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Hellenic reconstruction shelf:
    # reconstructed headwords with descendant trees into Ancient Greek and
    # Mycenaean Greek.
    #
    # Stored language grk-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Hellenic/ — no per-language page (404: below
    # kaikki's listing threshold); 253 records in the 2026-10-30 extraction (the
    # grk-pro split of the held raw dump). Dry parse through the house parser:
    # 253 entries / 1539 reflex rows (238 etymon + 1301 descendant), 0 glossless,
    # 0 headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryGrkPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-grk-pro",
        name: "Wiktionary Proto-Hellenic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Hellenic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoHellenic.jsonl"
      LANG_CODE = "grk-pro"
      DICTIONARY_SLUG = "wiktionary-grk-pro"
      LANGUAGE = "grk-pro"
      TITLE = "Wiktionary — Proto-Hellenic (kaikki.org extract)"
    end
  end
end
