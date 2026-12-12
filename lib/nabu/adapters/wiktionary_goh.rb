# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old High German: English Wiktionary's Old High German entries
    # from kaikki.org's wiktextract extraction (the lang_code "goh" split), on
    # the shared WiktionaryKaikki base — the first full Old High German
    # dictionary shelf: lemmas with Proto-West Germanic and Proto-Germanic
    # etymons and descendant trees into Middle High German, German and the
    # dialects.
    #
    # Stored language goh (639-3, the registry anchor; the rea tag).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20High%20German/ — "3,519 distinct
    # words"; 3,744 records in the 2026-10-30 extraction (the per-language
    # file, 9,558,287 B). Census through the house parser: 3,744 entries /
    # 26,965 reflex rows (2,293 etymon + 24,672 descendant) / 2 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryGoh < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-goh",
        name: "Wiktionary Old High German — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20High%20German/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldHighGerman.jsonl"
      LANG_CODE = "goh"
      DICTIONARY_SLUG = "wiktionary-goh"
      LANGUAGE = "goh"
      TITLE = "Wiktionary — Old High German (kaikki.org extract)"
    end
  end
end
