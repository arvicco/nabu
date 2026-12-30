# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Central-Eastern Malayo-Polynesian: English Wiktionary's Proto-Central-Eastern
    # Malayo-Polynesian entries from kaikki.org's wiktextract extraction (the lang_code
    # "poz-cet-pro" split), on the shared WiktionaryKaikki base — a Proto-Central-Eastern
    # Malayo-Polynesian reconstruction shelf: reconstructed headwords with descendant trees into
    # Central Malayo-Polynesian (Tetum, Bima, Leti, Yamdena) and Eastern Malayo-Polynesian (South
    # Halmahera–West New Guinea and Oceanic).
    #
    # Stored language poz-cet-pro — Wiktionary's code, verbatim; it reaches poz-cet:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Central-Eastern%20Malayo-Polynesian/ — below kaikki's
    # listing threshold (no shelf this small has a per-language page; not requested); 18 records in
    # the 2026-10-30 extraction (the poz-cet-pro split of the held raw dump). Dry parse through the
    # house parser: 18 entries / 155 reflex rows (0 etymon + 155 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryPozCetPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-cet-pro",
        name: "Wiktionary Proto-Central-Eastern Malayo-Polynesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Central-Eastern%20Malayo-Polynesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoCentralEasternMalayoPolynesian.jsonl"
      LANG_CODE = "poz-cet-pro"
      DICTIONARY_SLUG = "wiktionary-poz-cet-pro"
      LANGUAGE = "poz-cet-pro"
      TITLE = "Wiktionary — Proto-Central-Eastern Malayo-Polynesian (kaikki.org extract)"
    end
  end
end
