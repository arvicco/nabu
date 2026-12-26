# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Cornish: English Wiktionary's Old Cornish entries
    # from kaikki.org's wiktextract extraction (the lang_code "oco"
    # split), on the shared WiktionaryKaikki base — Old Cornish words with
    # Proto-Brythonic etymons and descendants into Middle and Modern
    # Cornish.
    #
    # Stored language oco — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20Cornish/ — no per-language page (404: below
    # kaikki's listing threshold); 16 records in the 2026-10-30 extraction (the
    # oco split of the held raw dump).
    # Dry parse through the house parser: 16 entries / 47 reflex rows (29
    # etymon + 18 descendant), 0 glossless, 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionaryOco < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-oco",
        name: "Wiktionary Old Cornish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Cornish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldCornish.jsonl"
      LANG_CODE = "oco"
      DICTIONARY_SLUG = "wiktionary-oco"
      LANGUAGE = "oco"
      TITLE = "Wiktionary — Old Cornish (kaikki.org extract)"
    end
  end
end
