# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Scottish Gaelic: English Wiktionary's Scottish Gaelic entries
    # from kaikki.org's wiktextract extraction (the lang_code "gd" split), on
    # the shared WiktionaryKaikki base — the library's first Scottish Gaelic
    # dictionary: lemmas with Old Irish, Middle Irish and Proto-Celtic
    # etymons.
    #
    # Stored language gla (639-3; the registry anchors gd, gla aliasing
    # there).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Scottish%20Gaelic/ — "17,138 distinct
    # words"; 18,271 records in the 2026-10-30 extraction (the per-language
    # file, 30,921,470 B). Census through the house parser: 18,271 entries /
    # 5,731 reflex rows (5,530 etymon + 201 descendant) / 1 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryGd < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-gd",
        name: "Wiktionary Scottish Gaelic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Scottish%20Gaelic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ScottishGaelic.jsonl"
      LANG_CODE = "gd"
      DICTIONARY_SLUG = "wiktionary-gd"
      LANGUAGE = "gla"
      TITLE = "Wiktionary — Scottish Gaelic (kaikki.org extract)"
    end
  end
end
