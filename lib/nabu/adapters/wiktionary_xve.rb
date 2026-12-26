# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Venetic: English Wiktionary's Venetic entries from
    # kaikki.org's wiktextract extraction (the lang_code "xve" split), on
    # the shared WiktionaryKaikki base — Venetic words of the inscriptions
    # with Proto-Indo-European etymons.
    #
    # Stored language xve — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Venetic/ — no per-language page (404: below
    # kaikki's listing threshold); 18 records in the 2026-10-30 extraction (the
    # xve split of the held raw dump).
    # Dry parse through the house parser: 18 entries / 27 reflex rows (26
    # etymon + 1 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXve < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xve",
        name: "Wiktionary Venetic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Venetic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Venetic.jsonl"
      LANG_CODE = "xve"
      DICTIONARY_SLUG = "wiktionary-xve"
      LANGUAGE = "xve"
      TITLE = "Wiktionary — Venetic (kaikki.org extract)"
    end
  end
end
