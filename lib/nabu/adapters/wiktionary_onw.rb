# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Nubian: English Wiktionary's Old Nubian entries from
    # kaikki.org's wiktextract extraction (the lang_code "onw" split), on
    # the shared WiktionaryKaikki base — Old Nubian words and names of the
    # Christian manuscripts with Coptic, Greek and Hebrew etymons and
    # descendants into Nobiin.
    #
    # Stored language onw — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20Nubian/ — no per-language page (404: below
    # kaikki's listing threshold); 247 records in the 2026-10-30 extraction (the
    # onw split of the held raw dump).
    # Dry parse through the house parser: 247 entries / 246 reflex rows
    # (211 etymon + 35 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryOnw < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-onw",
        name: "Wiktionary Old Nubian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Nubian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldNubian.jsonl"
      LANG_CODE = "onw"
      DICTIONARY_SLUG = "wiktionary-onw"
      LANGUAGE = "onw"
      TITLE = "Wiktionary — Old Nubian (kaikki.org extract)"
    end
  end
end
