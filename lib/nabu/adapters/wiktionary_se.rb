# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Northern Sami: English Wiktionary's Northern Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "se" split), on the
    # shared WiktionaryKaikki base — the library's first North Sámi dictionary:
    # lemmas with Proto-Samic etymons and the Nordic loan edges.
    #
    # Stored language sme (Wiktionary's code is se; the stored tag is the
    # registry anchor).
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Northern%20Sami/ — "5,531 distinct words";
    # 5,884 records in the 2026-10-30 extraction (the se split of the held raw
    # dump). Dry parse through the house parser: 5,884 entries / 2,177 reflex
    # rows (2,133 etymon + 44 descendant), 159 glossless, 0 headwordless skips.
    # Of the records, 1,604 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionarySe < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-se",
        name: "Wiktionary Northern Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Northern%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-NorthernSami.jsonl"
      LANG_CODE = "se"
      DICTIONARY_SLUG = "wiktionary-se"
      LANGUAGE = "sme"
      TITLE = "Wiktionary — Northern Sami (kaikki.org extract)"
    end
  end
end
