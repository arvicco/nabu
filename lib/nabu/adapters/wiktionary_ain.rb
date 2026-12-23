# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ainu: English Wiktionary's Ainu entries from kaikki.org's
    # wiktextract extraction (the lang_code "ain" split), on the shared
    # WiktionaryKaikki base — the library's first Ainu dictionary: a modern
    # lexicon of the isolate of Hokkaido, Sakhalin and the Kurils, with the
    # Japanese loan edges.
    #
    # Stored language ain — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Ainu/ — "1,982 distinct words"; 2,078
    # records in the 2026-10-30 extraction (the ain split of the held raw dump).
    # Dry parse through the house parser: 2,078 entries / 202 reflex rows (110
    # etymon + 92 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 13 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryAin < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ain",
        name: "Wiktionary Ainu — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ainu/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Ainu.jsonl"
      LANG_CODE = "ain"
      DICTIONARY_SLUG = "wiktionary-ain"
      LANGUAGE = "ain"
      TITLE = "Wiktionary — Ainu (kaikki.org extract)"
    end
  end
end
