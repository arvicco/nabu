# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ge'ez: English Wiktionary's Ge'ez entries from kaikki.org's
    # wiktextract extraction (the lang_code "gez" split), on the shared
    # WiktionaryKaikki base — the library's first Wiktionary Geʿez shelf: lemmas
    # with Proto-Semitic etymons, the Arabic, Aramaic and Greek loan sources,
    # and descendant trees into Amharic, Tigrinya and Tigre.
    #
    # Stored language gez — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Ge'ez/ — "513 distinct words"; 527 records
    # in the 2026-10-30 extraction (the gez split of the held raw dump). Dry
    # parse through the house parser: 527 entries / 308 reflex rows (190 etymon
    # + 118 descendant), 0 glossless, 0 headwordless skips. Of the records, 22
    # are form-of only (every sense an inflected-form pointer); the family rule
    # loads them as entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryGez < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-gez",
        name: "Wiktionary Ge'ez — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ge'ez/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Geez.jsonl"
      LANG_CODE = "gez"
      DICTIONARY_SLUG = "wiktionary-gez"
      LANGUAGE = "gez"
      TITLE = "Wiktionary — Ge'ez (kaikki.org extract)"
    end
  end
end
