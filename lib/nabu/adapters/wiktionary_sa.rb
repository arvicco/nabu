# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Sanskrit: English Wiktionary's Sanskrit entries from
    # kaikki.org's wiktextract extraction (the lang_code "sa" split), on the
    # shared WiktionaryKaikki base — a Sanskrit dictionary of Wiktionary's
    # lemmas with Proto-Indo-Iranian, Proto-Indo-Aryan and PIE etymons and
    # descendant trees into the Prakrits, Pali and the New Indo-Aryan
    # languages (54,815 descendant rows).
    #
    # Stored language san (639-3, the mw/dcs tag; Wiktionary's lang_code sa
    # stays in the raw record).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Sanskrit/ — "11,760 distinct words";
    # 15,065 records in the 2026-10-30 extraction (the per-language file,
    # 147,956,911 B). Census through the house parser: 15,065 entries / 61,763
    # reflex rows (6,948 etymon + 54,815 descendant) / 26 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionarySa < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sa",
        name: "Wiktionary Sanskrit — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Sanskrit/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Sanskrit.jsonl"
      LANG_CODE = "sa"
      DICTIONARY_SLUG = "wiktionary-sa"
      LANGUAGE = "san"
      TITLE = "Wiktionary — Sanskrit (kaikki.org extract)"
    end
  end
end
