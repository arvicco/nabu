# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Livvi: English Wiktionary's Livvi entries from kaikki.org's
    # wiktextract extraction (the lang_code "olo" split), on the shared
    # WiktionaryKaikki base — the library's first English-glossed Livvi lexicon:
    # lemmas with Proto-Finnic etymons.
    #
    # Stored language olo — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Livvi/ — "582 distinct words"; 615 records in
    # the 2026-10-30 extraction (the olo split of the held raw dump). Dry parse
    # through the house parser: 615 entries / 409 reflex rows (408 etymon + 1
    # descendant), 0 glossless, 0 headwordless skips. Of the records, 14 are form-of
    # only (every sense an inflected-form pointer); the family rule loads them as
    # entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryOlo < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-olo",
        name: "Wiktionary Livvi — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Livvi/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Livvi.jsonl"
      LANG_CODE = "olo"
      DICTIONARY_SLUG = "wiktionary-olo"
      LANGUAGE = "olo"
      TITLE = "Wiktionary — Livvi (kaikki.org extract)"
    end
  end
end
