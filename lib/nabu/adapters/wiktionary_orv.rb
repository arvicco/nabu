# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old East Slavic: English Wiktionary's Old East Slavic entries
    # from kaikki.org's wiktextract extraction (the lang_code "orv" split), on
    # the shared WiktionaryKaikki base — the first Old East Slavic dictionary
    # shelf of any size: lemmas with Proto-Slavic, Balto-Slavic and Old Church
    # Slavonic etymons and descendant trees into Ukrainian, Belarusian,
    # Russian and Old Ruthenian.
    #
    # Stored language orv (639-3, the registry anchor; the birchbark/TOROT
    # tag).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20East%20Slavic/ — "866 distinct
    # words"; 901 records in the 2026-10-30 extraction (the per-language file,
    # 5,319,192 B). Census through the house parser: 901 entries / 6,195
    # reflex rows (863 etymon + 5,332 descendant) / 8 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryOrv < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-orv",
        name: "Wiktionary Old East Slavic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20East%20Slavic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldEastSlavic.jsonl"
      LANG_CODE = "orv"
      DICTIONARY_SLUG = "wiktionary-orv"
      LANGUAGE = "orv"
      TITLE = "Wiktionary — Old East Slavic (kaikki.org extract)"
    end
  end
end
