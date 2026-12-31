# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Eastern Polynesian: English Wiktionary's Proto-Eastern Polynesian entries
    # from kaikki.org's wiktextract extraction (the lang_code "poz-pep-pro" split), on the shared
    # WiktionaryKaikki base — a Proto-Eastern Polynesian reconstruction shelf: reconstructed
    # headwords with descendant trees into Hawaiian, Māori, Tahitian, Rapa Nui, Marquesan,
    # Mangarevan and Rarotongan.
    #
    # Stored language poz-pep-pro — Wiktionary's code, verbatim; it reaches poz-pep:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Eastern%20Polynesian/ — below kaikki's listing threshold
    # (no shelf this small has a per-language page; not requested); 3 records in the 2026-10-30
    # extraction (the poz-pep-pro split of the held raw dump). Dry parse through the house parser: 3
    # entries / 28 reflex rows (12 etymon + 16 descendant), 0 glossless, 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionaryPozPepPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-pep-pro",
        name: "Wiktionary Proto-Eastern Polynesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Eastern%20Polynesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoEasternPolynesian.jsonl"
      LANG_CODE = "poz-pep-pro"
      DICTIONARY_SLUG = "wiktionary-poz-pep-pro"
      LANGUAGE = "poz-pep-pro"
      TITLE = "Wiktionary — Proto-Eastern Polynesian (kaikki.org extract)"
    end
  end
end
