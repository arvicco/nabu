# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Welsh: English Wiktionary's Welsh entries from kaikki.org's
    # wiktextract extraction (the lang_code "cy" split), on the shared
    # WiktionaryKaikki base — a Welsh dictionary shelf, mostly the modern
    # lexicon, taken for the Middle Welsh and Proto-Brythonic etymons and
    # historical forms its entries cite.
    #
    # Stored language cym (Wiktionary's code is cy; the stored tag is the 639-3
    # code the codemap resolves).
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Welsh/ — "26,707 distinct words"; 28,601
    # records in the 2026-10-30 extraction (the cy split of the held raw dump).
    # Dry parse through the house parser: 28,601 entries / 9,926 reflex rows
    # (9,816 etymon + 110 descendant), 6 glossless, 0 headwordless skips. Of the
    # records, 8,729 are form-of only (every sense an inflected-form pointer);
    # the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryCy < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cy",
        name: "Wiktionary Welsh — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Welsh/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Welsh.jsonl"
      LANG_CODE = "cy"
      DICTIONARY_SLUG = "wiktionary-cy"
      LANGUAGE = "cym"
      TITLE = "Wiktionary — Welsh (kaikki.org extract)"
    end
  end
end
