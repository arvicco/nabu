# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Oscan: English Wiktionary's Oscan entries from
    # kaikki.org's wiktextract extraction (the lang_code "osc" split), on
    # the shared WiktionaryKaikki base — Oscan words of the Sabellic
    # inscriptions in all three of their alphabets, with Proto-Italic and
    # Proto-Indo-European etymons.
    #
    # Stored language osc — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Oscan/ — no per-language page (404: below
    # kaikki's listing threshold); 299 records in the 2026-10-30 extraction (the
    # osc split of the held raw dump).
    # Dry parse through the house parser: 299 entries / 333 reflex rows
    # (322 etymon + 11 descendant), 0 glossless, 31 form-of only (loaded
    # under the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryOsc < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-osc",
        name: "Wiktionary Oscan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Oscan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Oscan.jsonl"
      LANG_CODE = "osc"
      DICTIONARY_SLUG = "wiktionary-osc"
      LANGUAGE = "osc"
      TITLE = "Wiktionary — Oscan (kaikki.org extract)"
    end
  end
end
