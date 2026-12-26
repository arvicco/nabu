# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Iberian: English Wiktionary's Iberian entries from
    # kaikki.org's wiktextract extraction (the lang_code "xib" split), on
    # the shared WiktionaryKaikki base — Iberian words and numerals as the
    # field reads them, without etymons (the language is unclassified).
    #
    # Stored language xib — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Iberian/ — no per-language page (404: below
    # kaikki's listing threshold); 45 records in the 2026-10-30 extraction (the
    # xib split of the held raw dump).
    # Dry parse through the house parser: 45 entries / 0 reflex rows (0
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXib < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xib",
        name: "Wiktionary Iberian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Iberian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Iberian.jsonl"
      LANG_CODE = "xib"
      DICTIONARY_SLUG = "wiktionary-xib"
      LANGUAGE = "xib"
      TITLE = "Wiktionary — Iberian (kaikki.org extract)"
    end
  end
end
