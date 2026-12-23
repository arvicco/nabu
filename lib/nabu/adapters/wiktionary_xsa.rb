# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Sabaean: English Wiktionary's Sabaean entries from kaikki.org's
    # wiktextract extraction (the lang_code "xsa" split), on the shared
    # WiktionaryKaikki base — the library's first Sabaean dictionary rows:
    # Sabaic lemmas of the South Arabian inscriptions with Proto-Semitic
    # etymons.
    #
    # Stored language xsa — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Sabaean/ — "238 distinct words"; 321 records
    # in the 2026-10-30 extraction (the xsa split of the held raw dump). Dry
    # parse through the house parser: 321 entries / 108 reflex rows (107 etymon
    # + 1 descendant), 0 glossless, 0 headwordless skips. Of the records, 20 are
    # form-of only (every sense an inflected-form pointer); the family rule
    # loads them as entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryXsa < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xsa",
        name: "Wiktionary Sabaean — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Sabaean/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Sabaean.jsonl"
      LANG_CODE = "xsa"
      DICTIONARY_SLUG = "wiktionary-xsa"
      LANGUAGE = "xsa"
      TITLE = "Wiktionary — Sabaean (kaikki.org extract)"
    end
  end
end
