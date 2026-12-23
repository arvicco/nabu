# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Nivkh: English Wiktionary's Nivkh entries from kaikki.org's
    # wiktextract extraction (the lang_code "niv" split), on the shared
    # WiktionaryKaikki base — the library's first Nivkh dictionary rows: a
    # modern lexicon of the isolate of the Amur and Sakhalin.
    #
    # Stored language niv — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Nivkh/ — "696 distinct words"; 727 records
    # in the 2026-10-30 extraction (the niv split of the held raw dump). Dry
    # parse through the house parser: 727 entries / 44 reflex rows (40 etymon +
    # 4 descendant), 0 glossless, 0 headwordless skips. Of the records, 25 are
    # form-of only (every sense an inflected-form pointer); the family rule
    # loads them as entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryNiv < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-niv",
        name: "Wiktionary Nivkh — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Nivkh/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Nivkh.jsonl"
      LANG_CODE = "niv"
      DICTIONARY_SLUG = "wiktionary-niv"
      LANGUAGE = "niv"
      TITLE = "Wiktionary — Nivkh (kaikki.org extract)"
    end
  end
end
