# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Lepontic: English Wiktionary's Lepontic entries from
    # kaikki.org's wiktextract extraction (the lang_code "xlp" split), on
    # the shared WiktionaryKaikki base — Lepontic words, suffixes and
    # names of the Cisalpine inscriptions.
    #
    # Stored language xlp — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Lepontic/ — no per-language page (404: below
    # kaikki's listing threshold); 20 records in the 2026-10-30 extraction (the
    # xlp split of the held raw dump).
    # Dry parse through the house parser: 20 entries / 7 reflex rows (7
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXlp < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xlp",
        name: "Wiktionary Lepontic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Lepontic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Lepontic.jsonl"
      LANG_CODE = "xlp"
      DICTIONARY_SLUG = "wiktionary-xlp"
      LANGUAGE = "xlp"
      TITLE = "Wiktionary — Lepontic (kaikki.org extract)"
    end
  end
end
