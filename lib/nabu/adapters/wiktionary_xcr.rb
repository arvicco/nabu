# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Carian: English Wiktionary's Carian entries from
    # kaikki.org's wiktextract extraction (the lang_code "xcr" split), on
    # the shared WiktionaryKaikki base — the Carian alphabet's letter
    # records (49 of the 57) and a handful of words.
    #
    # Stored language xcr — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Carian/ — no per-language page (404: below
    # kaikki's listing threshold); 57 records in the 2026-10-30 extraction (the
    # xcr split of the held raw dump).
    # Dry parse through the house parser: 57 entries / 4 reflex rows (4
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXcr < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xcr",
        name: "Wiktionary Carian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Carian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Carian.jsonl"
      LANG_CODE = "xcr"
      DICTIONARY_SLUG = "wiktionary-xcr"
      LANGUAGE = "xcr"
      TITLE = "Wiktionary — Carian (kaikki.org extract)"
    end
  end
end
