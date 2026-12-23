# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Malayo-Polynesian: English Wiktionary's
    # Proto-Malayo-Polynesian entries from kaikki.org's wiktextract extraction
    # (the lang_code "poz-pro" split), on the shared WiktionaryKaikki base — a
    # Proto-Malayo-Polynesian reconstruction shelf: reconstructed headwords with
    # Proto-Austronesian etymons and descendant trees into the Malayo-Polynesian
    # languages of island Southeast Asia and the Pacific.
    #
    # Stored language poz-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Malayo-Polynesian/ — "685 distinct
    # words"; 741 records in the 2026-10-30 extraction (the poz-pro split of the
    # held raw dump). Dry parse through the house parser: 741 entries / 12,241
    # reflex rows (14 etymon + 12,227 descendant), 1 glossless, 0 headwordless
    # skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryPozPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-pro",
        name: "Wiktionary Proto-Malayo-Polynesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Malayo-Polynesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMalayoPolynesian.jsonl"
      LANG_CODE = "poz-pro"
      DICTIONARY_SLUG = "wiktionary-poz-pro"
      LANGUAGE = "poz-pro"
      TITLE = "Wiktionary — Proto-Malayo-Polynesian (kaikki.org extract)"
    end
  end
end
