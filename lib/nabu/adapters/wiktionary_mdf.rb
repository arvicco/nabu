# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Moksha: English Wiktionary's Moksha entries from kaikki.org's
    # wiktextract extraction (the lang_code "mdf" split), on the shared
    # WiktionaryKaikki base — the library's first Moksha dictionary: lemmas with
    # Proto-Mordvinic and Proto-Uralic etymons.
    #
    # Stored language mdf — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Moksha/ — "2,422 distinct words"; 2,566
    # records in the 2026-10-30 extraction (the mdf split of the held raw dump).
    # Dry parse through the house parser: 2,566 entries / 315 reflex rows (315
    # etymon + 0 descendant), 1 glossless, 0 headwordless skips. Of the records,
    # 1,812 are form-of only (every sense an inflected-form pointer); the family
    # rule loads them as entries. Route and license: the WiktionaryKaikki class
    # note.
    class WiktionaryMdf < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mdf",
        name: "Wiktionary Moksha — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Moksha/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Moksha.jsonl"
      LANG_CODE = "mdf"
      DICTIONARY_SLUG = "wiktionary-mdf"
      LANGUAGE = "mdf"
      TITLE = "Wiktionary — Moksha (kaikki.org extract)"
    end
  end
end
