# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Saxon: English Wiktionary's Old Saxon entries from
    # kaikki.org's wiktextract extraction (the lang_code "osx" split), on the
    # shared WiktionaryKaikki base — the library's first Old Saxon dictionary:
    # lemmas with Proto-West Germanic and Proto-Germanic etymons and
    # descendant trees into Middle Low German and Low German.
    #
    # Stored language osx (639-3, the registry anchor; the rea tag).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Saxon/ — "2,236 distinct words";
    # 2,337 records in the 2026-10-30 extraction (the per-language file,
    # 8,157,056 B). Census through the house parser: 2,337 entries / 9,860
    # reflex rows (1,714 etymon + 8,146 descendant) / 0 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryOsx < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-osx",
        name: "Wiktionary Old Saxon — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Saxon/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldSaxon.jsonl"
      LANG_CODE = "osx"
      DICTIONARY_SLUG = "wiktionary-osx"
      LANGUAGE = "osx"
      TITLE = "Wiktionary — Old Saxon (kaikki.org extract)"
    end
  end
end
