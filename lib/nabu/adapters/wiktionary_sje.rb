# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Pite Sami: English Wiktionary's Pite Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "sje" split), on the
    # shared WiktionaryKaikki base — the library's first Pite Sámi dictionary:
    # lemmas with Proto-Samic etymons.
    #
    # Stored language sje — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Pite%20Sami/ — "530 distinct words"; 531
    # records in the 2026-10-30 extraction (the sje split of the held raw dump).
    # Dry parse through the house parser: 531 entries / 503 reflex rows (503
    # etymon + 0 descendant), 303 glossless, 0 headwordless skips. Of the
    # records, 1 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionarySje < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sje",
        name: "Wiktionary Pite Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Pite%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-PiteSami.jsonl"
      LANG_CODE = "sje"
      DICTIONARY_SLUG = "wiktionary-sje"
      LANGUAGE = "sje"
      TITLE = "Wiktionary — Pite Sami (kaikki.org extract)"
    end
  end
end
