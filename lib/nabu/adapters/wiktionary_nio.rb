# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Nganasan: English Wiktionary's Nganasan entries from kaikki.org's
    # wiktextract extraction (the lang_code "nio" split), on the shared
    # WiktionaryKaikki base — the library's first Nganasan dictionary: lemmas with
    # Proto-Samoyedic etymons.
    #
    # Stored language nio — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Nganasan/ — no per-language page (below kaikki's
    # listing threshold); 103 records in the 2026-10-30 extraction (the nio split of
    # the held raw dump). Dry parse through the house parser: 103 entries / 83
    # reflex rows (83 etymon + 0 descendant), 0 glossless, 0 headwordless skips. Of
    # the records, 2 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryNio < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-nio",
        name: "Wiktionary Nganasan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Nganasan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Nganasan.jsonl"
      LANG_CODE = "nio"
      DICTIONARY_SLUG = "wiktionary-nio"
      LANGUAGE = "nio"
      TITLE = "Wiktionary — Nganasan (kaikki.org extract)"
    end
  end
end
