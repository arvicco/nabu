# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Inari Sami: English Wiktionary's Inari Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "smn" split), on the
    # shared WiktionaryKaikki base — the library's first Inari Sámi dictionary:
    # lemmas with Proto-Samic etymons.
    #
    # Stored language smn — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Inari%20Sami/ — "589 distinct words"; 595
    # records in the 2026-10-30 extraction (the smn split of the held raw dump).
    # Dry parse through the house parser: 595 entries / 440 reflex rows (439
    # etymon + 1 descendant), 25 glossless, 0 headwordless skips. Of the
    # records, 3 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionarySmn < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-smn",
        name: "Wiktionary Inari Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Inari%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-InariSami.jsonl"
      LANG_CODE = "smn"
      DICTIONARY_SLUG = "wiktionary-smn"
      LANGUAGE = "smn"
      TITLE = "Wiktionary — Inari Sami (kaikki.org extract)"
    end
  end
end
