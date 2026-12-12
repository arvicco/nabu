# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Polish: English Wiktionary's Old Polish entries from
    # kaikki.org's wiktextract extraction (the lang_code "zlw-opl" split), on
    # the shared WiktionaryKaikki base — the library's first Old Polish
    # dictionary: lemmas of the 12th–15th c. language with Proto-Slavic
    # etymons and descendant trees into Polish, Silesian and the East Slavic
    # loan lanes.
    #
    # Stored language zlw-opl — Wiktionary's own code, verbatim (no ISO code;
    # the wiktionary-trk-oat stance).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Polish/ — "3,166 distinct words";
    # 3,353 records in the 2026-10-30 extraction (the per-language file,
    # 23,454,807 B). Census through the house parser: 3,353 entries / 6,451
    # reflex rows (181 etymon + 6,270 descendant) / 0 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryZlwOpl < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-zlw-opl",
        name: "Wiktionary Old Polish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Polish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldPolish.jsonl"
      LANG_CODE = "zlw-opl"
      DICTIONARY_SLUG = "wiktionary-zlw-opl"
      LANGUAGE = "zlw-opl"
      TITLE = "Wiktionary — Old Polish (kaikki.org extract)"
    end
  end
end
