# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Phrygian: English Wiktionary's Phrygian entries from
    # kaikki.org's wiktextract extraction (the lang_code "xpg" split), on
    # the shared WiktionaryKaikki base — Old and New Phrygian words of the
    # inscriptions with Proto-Indo-European etymons.
    #
    # Stored language xpg — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Phrygian/ — no per-language page (404: below
    # kaikki's listing threshold); 117 records in the 2026-10-30 extraction (the
    # xpg split of the held raw dump).
    # Dry parse through the house parser: 117 entries / 96 reflex rows (79
    # etymon + 17 descendant), 0 glossless, 2 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryXpg < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xpg",
        name: "Wiktionary Phrygian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Phrygian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Phrygian.jsonl"
      LANG_CODE = "xpg"
      DICTIONARY_SLUG = "wiktionary-xpg"
      LANGUAGE = "xpg"
      TITLE = "Wiktionary — Phrygian (kaikki.org extract)"
    end
  end
end
