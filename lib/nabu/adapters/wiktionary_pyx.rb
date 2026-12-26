# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Pyu: English Wiktionary's Pyu entries from kaikki.org's
    # wiktextract extraction (the lang_code "pyx" split), on the shared
    # WiktionaryKaikki base — Pyu numerals and words read from the
    # inscriptions, with Proto-Sino-Tibetan etymons.
    #
    # Stored language pyx — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Pyu%20%28Myanmar%29/ — no per-language page (404: below
    # kaikki's listing threshold); 17 records in the 2026-10-30 extraction (the
    # pyx split of the held raw dump).
    # Dry parse through the house parser: 17 entries / 4 reflex rows (4
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryPyx < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-pyx",
        name: "Wiktionary Pyu — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Pyu%20%28Myanmar%29/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-PyuMyanmar.jsonl"
      LANG_CODE = "pyx"
      DICTIONARY_SLUG = "wiktionary-pyx"
      LANGUAGE = "pyx"
      TITLE = "Wiktionary — Pyu (kaikki.org extract)"
    end
  end
end
