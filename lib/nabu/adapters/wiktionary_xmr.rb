# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Meroitic: English Wiktionary's Meroitic entries from
    # kaikki.org's wiktextract extraction (the lang_code "xmr" split), on
    # the shared WiktionaryKaikki base — the Meroitic words and names
    # whose sense the field has established, with Egyptian and Demotic
    # etymons.
    #
    # Stored language xmr — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Meroitic/ — no per-language page (404: below
    # kaikki's listing threshold); 53 records in the 2026-10-30 extraction (the
    # xmr split of the held raw dump).
    # Dry parse through the house parser: 53 entries / 53 reflex rows (28
    # etymon + 25 descendant), 0 glossless, 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionaryXmr < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xmr",
        name: "Wiktionary Meroitic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Meroitic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Meroitic.jsonl"
      LANG_CODE = "xmr"
      DICTIONARY_SLUG = "wiktionary-xmr"
      LANGUAGE = "xmr"
      TITLE = "Wiktionary — Meroitic (kaikki.org extract)"
    end
  end
end
