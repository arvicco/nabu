# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Erzya: English Wiktionary's Erzya entries from kaikki.org's
    # wiktextract extraction (the lang_code "myv" split), on the shared
    # WiktionaryKaikki base — the library's first Erzya dictionary: lemmas with
    # Proto-Mordvinic and Proto-Uralic etymons.
    #
    # Stored language myv — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Erzya/ — "1,023 distinct words"; 1,071
    # records in the 2026-10-30 extraction (the myv split of the held raw dump).
    # Dry parse through the house parser: 1,071 entries / 834 reflex rows (834
    # etymon + 0 descendant), 16 glossless, 0 headwordless skips. Of the
    # records, 15 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryMyv < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-myv",
        name: "Wiktionary Erzya — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Erzya/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Erzya.jsonl"
      LANG_CODE = "myv"
      DICTIONARY_SLUG = "wiktionary-myv"
      LANGUAGE = "myv"
      TITLE = "Wiktionary — Erzya (kaikki.org extract)"
    end
  end
end
