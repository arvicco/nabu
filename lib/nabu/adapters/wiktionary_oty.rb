# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Tamil: English Wiktionary's Old Tamil entries from
    # kaikki.org's wiktextract extraction (the lang_code "oty" split), on
    # the shared WiktionaryKaikki base — Old Tamil words in Tamil-Brāhmī
    # with Proto-Dravidian and Sanskrit etymons and descendant trees
    # (2,093 of the 2,520 descendant rows are the one travelling word for
    # ginger).
    #
    # Stored language oty — Wiktionary's code, verbatim (the universal codemap
    # row oty → ta:old places it on the Old Tamil stage).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20Tamil/ — no per-language page (404: below
    # kaikki's listing threshold); 140 records in the 2026-10-30 extraction (the
    # oty split of the held raw dump).
    # Dry parse through the house parser: 140 entries / 2,615 reflex rows
    # (95 etymon + 2,520 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryOty < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-oty",
        name: "Wiktionary Old Tamil — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Tamil/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldTamil.jsonl"
      LANG_CODE = "oty"
      DICTIONARY_SLUG = "wiktionary-oty"
      LANGUAGE = "oty"
      TITLE = "Wiktionary — Old Tamil (kaikki.org extract)"
    end
  end
end
