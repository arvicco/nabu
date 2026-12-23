# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Võro: English Wiktionary's Võro entries from kaikki.org's
    # wiktextract extraction (the lang_code "vro" split), on the shared
    # WiktionaryKaikki base — the library's first Võro dictionary: lemmas of the
    # South Estonian tradition with Proto-Finnic etymons.
    #
    # Stored language vro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/V%C3%B5ro/ — "606 distinct words"; 614
    # records in the 2026-10-30 extraction (the vro split of the held raw dump).
    # Dry parse through the house parser: 614 entries / 351 reflex rows (350
    # etymon + 1 descendant), 5 glossless, 0 headwordless skips. Of the records,
    # 80 are form-of only (every sense an inflected-form pointer); the family
    # rule loads them as entries. Route and license: the WiktionaryKaikki class
    # note.
    class WiktionaryVro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-vro",
        name: "Wiktionary Võro — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/V%C3%B5ro/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Voro.jsonl"
      LANG_CODE = "vro"
      DICTIONARY_SLUG = "wiktionary-vro"
      LANGUAGE = "vro"
      TITLE = "Wiktionary — Võro (kaikki.org extract)"
    end
  end
end
