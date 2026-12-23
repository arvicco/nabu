# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Eastern Mari: English Wiktionary's Eastern Mari entries from
    # kaikki.org's wiktextract extraction (the lang_code "mhr" split), on the
    # shared WiktionaryKaikki base — the library's first Mari dictionary:
    # Eastern (Meadow) Mari lemmas with Proto-Mari and Proto-Uralic etymons and
    # the Russian and Chuvash loan edges.
    #
    # Stored language mhr — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Eastern%20Mari/ — "1,220 distinct words";
    # 1,409 records in the 2026-10-30 extraction (the mhr split of the held raw
    # dump). Dry parse through the house parser: 1,409 entries / 652 reflex rows
    # (648 etymon + 4 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 261 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryMhr < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mhr",
        name: "Wiktionary Eastern Mari — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Eastern%20Mari/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-EasternMari.jsonl"
      LANG_CODE = "mhr"
      DICTIONARY_SLUG = "wiktionary-mhr"
      LANGUAGE = "mhr"
      TITLE = "Wiktionary — Eastern Mari (kaikki.org extract)"
    end
  end
end
