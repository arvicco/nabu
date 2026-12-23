# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Kildin Sami: English Wiktionary's Kildin Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "sjd" split), on the
    # shared WiktionaryKaikki base — the library's first Kildin Sámi dictionary:
    # lemmas with Proto-Samic etymons.
    #
    # Stored language sjd — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Kildin%20Sami/ — "1,483 distinct words";
    # 1,549 records in the 2026-10-30 extraction (the sjd split of the held raw
    # dump). Dry parse through the house parser: 1,549 entries / 1,189 reflex
    # rows (1,169 etymon + 20 descendant), 2 glossless, 0 headwordless skips. Of
    # the records, 77 are form-of only (every sense an inflected-form pointer);
    # the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionarySjd < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sjd",
        name: "Wiktionary Kildin Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Kildin%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-KildinSami.jsonl"
      LANG_CODE = "sjd"
      DICTIONARY_SLUG = "wiktionary-sjd"
      LANGUAGE = "sjd"
      TITLE = "Wiktionary — Kildin Sami (kaikki.org extract)"
    end
  end
end
