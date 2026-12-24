# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Komi-Permyak: English Wiktionary's Komi-Permyak entries from
    # kaikki.org's wiktextract extraction (the lang_code "koi" split), on the shared
    # WiktionaryKaikki base — the library's first Komi-Permyak dictionary: lemmas
    # with Proto-Permic and Proto-Uralic etymons.
    #
    # Stored language koi — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Komi-Permyak/ — no per-language page (below
    # kaikki's listing threshold); 345 records in the 2026-10-30 extraction (the koi
    # split of the held raw dump). Dry parse through the house parser: 345 entries /
    # 383 reflex rows (383 etymon + 0 descendant), 0 glossless, 0 headwordless
    # skips. Of the records, 2 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryKoi < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-koi",
        name: "Wiktionary Komi-Permyak — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Komi-Permyak/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-KomiPermyak.jsonl"
      LANG_CODE = "koi"
      DICTIONARY_SLUG = "wiktionary-koi"
      LANGUAGE = "koi"
      TITLE = "Wiktionary — Komi-Permyak (kaikki.org extract)"
    end
  end
end
