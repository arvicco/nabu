# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Phoenician: English Wiktionary's Phoenician entries from
    # kaikki.org's wiktextract extraction (the lang_code "phn" split), on the shared
    # WiktionaryKaikki base — the library's first Phoenician dictionary rows: lemmas
    # of the inscriptions with Proto-Semitic etymons and the letter names'
    # descendant trees into the Greek, Latin and Aramaic alphabets.
    #
    # Stored language phn — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Phoenician/ — no per-language page (below
    # kaikki's listing threshold); 193 records in the 2026-10-30 extraction (the phn
    # split of the held raw dump). Dry parse through the house parser: 193 entries /
    # 916 reflex rows (95 etymon + 821 descendant), 0 glossless, 0 headwordless
    # skips. Of the records, 3 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryPhn < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-phn",
        name: "Wiktionary Phoenician — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Phoenician/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Phoenician.jsonl"
      LANG_CODE = "phn"
      DICTIONARY_SLUG = "wiktionary-phn"
      LANGUAGE = "phn"
      TITLE = "Wiktionary — Phoenician (kaikki.org extract)"
    end
  end
end
