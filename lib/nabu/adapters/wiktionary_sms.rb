# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Skolt Sami: English Wiktionary's Skolt Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "sms" split), on the
    # shared WiktionaryKaikki base — the library's first Skolt Sámi dictionary:
    # lemmas with Proto-Samic etymons.
    #
    # Stored language sms — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Skolt%20Sami/ — "625 distinct words"; 635
    # records in the 2026-10-30 extraction (the sms split of the held raw dump).
    # Dry parse through the house parser: 635 entries / 447 reflex rows (447
    # etymon + 0 descendant), 17 glossless, 0 headwordless skips. Of the
    # records, 23 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionarySms < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sms",
        name: "Wiktionary Skolt Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Skolt%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-SkoltSami.jsonl"
      LANG_CODE = "sms"
      DICTIONARY_SLUG = "wiktionary-sms"
      LANGUAGE = "sms"
      TITLE = "Wiktionary — Skolt Sami (kaikki.org extract)"
    end
  end
end
