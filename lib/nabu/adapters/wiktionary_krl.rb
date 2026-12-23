# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Karelian: English Wiktionary's Karelian entries from
    # kaikki.org's wiktextract extraction (the lang_code "krl" split), on the
    # shared WiktionaryKaikki base — the library's first Karelian dictionary:
    # lemmas with Proto-Finnic etymons and the Russian loan edges.
    #
    # Stored language krl — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Karelian/ — "1,095 distinct words"; 1,171
    # records in the 2026-10-30 extraction (the krl split of the held raw dump).
    # Dry parse through the house parser: 1,171 entries / 820 reflex rows (816
    # etymon + 4 descendant), 1 glossless, 0 headwordless skips. Of the records,
    # 25 are form-of only (every sense an inflected-form pointer); the family
    # rule loads them as entries. Route and license: the WiktionaryKaikki class
    # note.
    class WiktionaryKrl < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-krl",
        name: "Wiktionary Karelian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Karelian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Karelian.jsonl"
      LANG_CODE = "krl"
      DICTIONARY_SLUG = "wiktionary-krl"
      LANGUAGE = "krl"
      TITLE = "Wiktionary — Karelian (kaikki.org extract)"
    end
  end
end
