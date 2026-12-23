# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ludian: English Wiktionary's Ludian entries from kaikki.org's
    # wiktextract extraction (the lang_code "lud" split), on the shared
    # WiktionaryKaikki base — the library's first Ludian dictionary: lemmas with
    # Proto-Finnic etymons.
    #
    # Stored language lud — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Ludian/ — "645 distinct words"; 663 records
    # in the 2026-10-30 extraction (the lud split of the held raw dump). Dry
    # parse through the house parser: 663 entries / 567 reflex rows (567 etymon
    # + 0 descendant), 0 glossless, 0 headwordless skips. Of the records, 2 are
    # form-of only (every sense an inflected-form pointer); the family rule
    # loads them as entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryLud < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-lud",
        name: "Wiktionary Ludian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ludian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Ludian.jsonl"
      LANG_CODE = "lud"
      DICTIONARY_SLUG = "wiktionary-lud"
      LANGUAGE = "lud"
      TITLE = "Wiktionary — Ludian (kaikki.org extract)"
    end
  end
end
