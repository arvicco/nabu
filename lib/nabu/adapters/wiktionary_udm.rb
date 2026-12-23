# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Udmurt: English Wiktionary's Udmurt entries from kaikki.org's
    # wiktextract extraction (the lang_code "udm" split), on the shared
    # WiktionaryKaikki base — the library's first Udmurt dictionary: lemmas with
    # Proto-Permic etymons and the Russian and Turkic loan edges.
    #
    # Stored language udm — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Udmurt/ — "1,326 distinct words"; 1,421
    # records in the 2026-10-30 extraction (the udm split of the held raw dump).
    # Dry parse through the house parser: 1,421 entries / 799 reflex rows (798
    # etymon + 1 descendant), 0 glossless, 0 headwordless skips. Of the records,
    # 75 are form-of only (every sense an inflected-form pointer); the family
    # rule loads them as entries. Route and license: the WiktionaryKaikki class
    # note.
    class WiktionaryUdm < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-udm",
        name: "Wiktionary Udmurt — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Udmurt/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Udmurt.jsonl"
      LANG_CODE = "udm"
      DICTIONARY_SLUG = "wiktionary-udm"
      LANGUAGE = "udm"
      TITLE = "Wiktionary — Udmurt (kaikki.org extract)"
    end
  end
end
