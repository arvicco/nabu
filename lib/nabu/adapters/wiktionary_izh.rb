# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ingrian: English Wiktionary's Ingrian entries from kaikki.org's
    # wiktextract extraction (the lang_code "izh" split), on the shared
    # WiktionaryKaikki base — the library's first Ingrian dictionary: lemmas
    # with Proto-Finnic etymons.
    #
    # Stored language izh — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Ingrian/ — "8,376 distinct words"; 9,187
    # records in the 2026-10-30 extraction (the izh split of the held raw dump).
    # Dry parse through the house parser: 9,187 entries / 3,717 reflex rows
    # (3,613 etymon + 104 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 767 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryIzh < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-izh",
        name: "Wiktionary Ingrian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ingrian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Ingrian.jsonl"
      LANG_CODE = "izh"
      DICTIONARY_SLUG = "wiktionary-izh"
      LANGUAGE = "izh"
      TITLE = "Wiktionary — Ingrian (kaikki.org extract)"
    end
  end
end
