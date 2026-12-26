# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Faliscan: English Wiktionary's Faliscan entries from
    # kaikki.org's wiktextract extraction (the lang_code "xfa" split), on
    # the shared WiktionaryKaikki base — Faliscan words of the
    # inscriptions with Proto-Italic etymons.
    #
    # Stored language xfa — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Faliscan/ — no per-language page (404: below
    # kaikki's listing threshold); 117 records in the 2026-10-30 extraction (the
    # xfa split of the held raw dump).
    # Dry parse through the house parser: 117 entries / 95 reflex rows (95
    # etymon + 0 descendant), 0 glossless, 8 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryXfa < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xfa",
        name: "Wiktionary Faliscan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Faliscan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Faliscan.jsonl"
      LANG_CODE = "xfa"
      DICTIONARY_SLUG = "wiktionary-xfa"
      LANGUAGE = "xfa"
      TITLE = "Wiktionary — Faliscan (kaikki.org extract)"
    end
  end
end
