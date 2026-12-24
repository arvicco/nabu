# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Southern Sami: English Wiktionary's Southern Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "sma" split), on the shared
    # WiktionaryKaikki base — the library's first South Sámi dictionary: lemmas with
    # Proto-Samic etymons.
    #
    # Stored language sma — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Southern%20Sami/ — no per-language page (below
    # kaikki's listing threshold); 263 records in the 2026-10-30 extraction (the sma
    # split of the held raw dump). Dry parse through the house parser: 263 entries /
    # 203 reflex rows (202 etymon + 1 descendant), 13 glossless, 0 headwordless
    # skips. Of the records, 1 is form-of only (every sense an inflected-form
    # pointer); the family rule loads it as an entry. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionarySma < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sma",
        name: "Wiktionary Southern Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Southern%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-SouthernSami.jsonl"
      LANG_CODE = "sma"
      DICTIONARY_SLUG = "wiktionary-sma"
      LANGUAGE = "sma"
      TITLE = "Wiktionary — Southern Sami (kaikki.org extract)"
    end
  end
end
