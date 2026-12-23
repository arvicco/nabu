# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Irish: English Wiktionary's Irish entries from kaikki.org's
    # wiktextract extraction (the lang_code "ga" split), on the shared
    # WiktionaryKaikki base — an Irish dictionary shelf, mostly the modern
    # lexicon, taken for the Old and Middle Irish etymons and historical forms
    # its entries cite.
    #
    # Stored language gle (Wiktionary's code is ga; the stored tag is the 639-3
    # code the codemap resolves).
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Irish/ — "33,909 distinct words"; 38,988
    # records in the 2026-10-30 extraction (the ga split of the held raw dump).
    # Dry parse through the house parser: 38,988 entries / 13,479 reflex rows
    # (12,687 etymon + 792 descendant), 0 glossless, 0 headwordless skips. Of
    # the records, 11,302 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryGa < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ga",
        name: "Wiktionary Irish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Irish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Irish.jsonl"
      LANG_CODE = "ga"
      DICTIONARY_SLUG = "wiktionary-ga"
      LANGUAGE = "gle"
      TITLE = "Wiktionary — Irish (kaikki.org extract)"
    end
  end
end
