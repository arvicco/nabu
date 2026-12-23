# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Northern Yukaghir: English Wiktionary's Northern Yukaghir
    # entries from kaikki.org's wiktextract extraction (the lang_code "ykg"
    # split), on the shared WiktionaryKaikki base — the library's first Tundra
    # (Northern) Yukaghir dictionary: a modern lexicon of a Siberian language,
    # with Proto-Yukaghir etymons.
    #
    # Stored language ykg — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Northern%20Yukaghir/ — "2,831 distinct
    # words"; 2,839 records in the 2026-10-30 extraction (the ykg split of the
    # held raw dump). Dry parse through the house parser: 2,839 entries / 2,779
    # reflex rows (2,779 etymon + 0 descendant), 0 glossless, 0 headwordless
    # skips. Of the records, 3 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryYkg < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ykg",
        name: "Wiktionary Northern Yukaghir — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Northern%20Yukaghir/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-NorthernYukaghir.jsonl"
      LANG_CODE = "ykg"
      DICTIONARY_SLUG = "wiktionary-ykg"
      LANGUAGE = "ykg"
      TITLE = "Wiktionary — Northern Yukaghir (kaikki.org extract)"
    end
  end
end
