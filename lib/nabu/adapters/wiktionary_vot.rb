# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Votic: English Wiktionary's Votic entries from kaikki.org's
    # wiktextract extraction (the lang_code "vot" split), on the shared
    # WiktionaryKaikki base — the library's first Votic dictionary: lemmas with
    # Proto-Finnic etymons.
    #
    # Stored language vot — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Votic/ — "3,316 distinct words"; 3,588
    # records in the 2026-10-30 extraction (the vot split of the held raw dump).
    # Dry parse through the house parser: 3,588 entries / 2,486 reflex rows
    # (2,469 etymon + 17 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 70 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryVot < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-vot",
        name: "Wiktionary Votic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Votic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Votic.jsonl"
      LANG_CODE = "vot"
      DICTIONARY_SLUG = "wiktionary-vot"
      LANGUAGE = "vot"
      TITLE = "Wiktionary — Votic (kaikki.org extract)"
    end
  end
end
