# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Basque: English Wiktionary's Basque entries from kaikki.org's
    # wiktextract extraction (the lang_code "eu" split), on the shared
    # WiktionaryKaikki base — a Basque dictionary shelf, mostly the modern
    # lexicon, with Proto-Basque etymons and the Latin and Romance loan edges.
    #
    # Stored language eus (Wiktionary's code is eu; the stored tag is the 639-3
    # code the codemap resolves).
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Basque/ — "17,736 distinct words"; 18,747
    # records in the 2026-10-30 extraction (the eu split of the held raw dump).
    # Dry parse through the house parser: 18,747 entries / 1,156 reflex rows
    # (773 etymon + 383 descendant), 10,180 glossless, 0 headwordless skips. Of
    # the records, 2,844 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryEu < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-eu",
        name: "Wiktionary Basque — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Basque/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Basque.jsonl"
      LANG_CODE = "eu"
      DICTIONARY_SLUG = "wiktionary-eu"
      LANGUAGE = "eus"
      TITLE = "Wiktionary — Basque (kaikki.org extract)"
    end
  end
end
