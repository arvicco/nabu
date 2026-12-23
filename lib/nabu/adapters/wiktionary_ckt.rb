# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Chukchi: English Wiktionary's Chukchi entries from kaikki.org's
    # wiktextract extraction (the lang_code "ckt" split), on the shared
    # WiktionaryKaikki base — the library's first Chukchi dictionary rows: a
    # modern lexicon of the Chukotko-Kamchatkan language of Chukotka.
    #
    # Stored language ckt — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Chukchi/ — no per-language page (below
    # kaikki's listing threshold); 142 records in the 2026-10-30 extraction (the
    # ckt split of the held raw dump). Dry parse through the house parser: 142
    # entries / 45 reflex rows (45 etymon + 0 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryCkt < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ckt",
        name: "Wiktionary Chukchi — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Chukchi/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Chukchi.jsonl"
      LANG_CODE = "ckt"
      DICTIONARY_SLUG = "wiktionary-ckt"
      LANGUAGE = "ckt"
      TITLE = "Wiktionary — Chukchi (kaikki.org extract)"
    end
  end
end
