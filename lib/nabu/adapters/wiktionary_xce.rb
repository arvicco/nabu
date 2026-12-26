# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Celtiberian: English Wiktionary's Celtiberian entries
    # from kaikki.org's wiktextract extraction (the lang_code "xce"
    # split), on the shared WiktionaryKaikki base — Celtiberian words of
    # the inscriptions with Proto-Celtic etymons.
    #
    # Stored language xce — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Celtiberian/ — no per-language page (404: below
    # kaikki's listing threshold); 12 records in the 2026-10-30 extraction (the
    # xce split of the held raw dump).
    # Dry parse through the house parser: 12 entries / 18 reflex rows (15
    # etymon + 3 descendant), 0 glossless, 1 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryXce < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xce",
        name: "Wiktionary Celtiberian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Celtiberian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Celtiberian.jsonl"
      LANG_CODE = "xce"
      DICTIONARY_SLUG = "wiktionary-xce"
      LANGUAGE = "xce"
      TITLE = "Wiktionary — Celtiberian (kaikki.org extract)"
    end
  end
end
