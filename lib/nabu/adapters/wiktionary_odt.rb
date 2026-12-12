# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Dutch: English Wiktionary's Old Dutch entries from
    # kaikki.org's wiktextract extraction (the lang_code "odt" split), on the
    # shared WiktionaryKaikki base — the library's first Old Dutch dictionary:
    # lemmas with Proto-West Germanic and Proto-Germanic etymons and
    # descendant trees into Middle Dutch (the wiktionary-dum crosswalk), Dutch
    # and Afrikaans.
    #
    # Stored language odt (639-3, the registry anchor).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Dutch/ — "1,814 distinct words";
    # 1,876 records in the 2026-10-30 extraction (the per-language file,
    # 7,708,252 B). Census through the house parser: 1,876 entries / 13,675
    # reflex rows (2,032 etymon + 11,643 descendant) / 2 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryOdt < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-odt",
        name: "Wiktionary Old Dutch — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Dutch/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldDutch.jsonl"
      LANG_CODE = "odt"
      DICTIONARY_SLUG = "wiktionary-odt"
      LANGUAGE = "odt"
      TITLE = "Wiktionary — Old Dutch (kaikki.org extract)"
    end
  end
end
