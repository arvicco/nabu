# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Lule Sami: English Wiktionary's Lule Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "smj" split), on the
    # shared WiktionaryKaikki base — the library's first Lule Sámi dictionary:
    # lemmas with Proto-Samic etymons.
    #
    # Stored language smj — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Lule%20Sami/ — "948 distinct words"; 970
    # records in the 2026-10-30 extraction (the smj split of the held raw dump).
    # Dry parse through the house parser: 970 entries / 740 reflex rows (740
    # etymon + 0 descendant), 99 glossless, 0 headwordless skips. Of the
    # records, 99 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionarySmj < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-smj",
        name: "Wiktionary Lule Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Lule%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-LuleSami.jsonl"
      LANG_CODE = "smj"
      DICTIONARY_SLUG = "wiktionary-smj"
      LANGUAGE = "smj"
      TITLE = "Wiktionary — Lule Sami (kaikki.org extract)"
    end
  end
end
