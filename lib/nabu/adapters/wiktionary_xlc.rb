# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Lycian: English Wiktionary's Lycian entries from kaikki.org's
    # wiktextract extraction (the lang_code "xlc" split), on the shared
    # WiktionaryKaikki base — the library's first Lycian dictionary rows: lemmas of
    # the inscriptions and the letters of the alphabet.
    #
    # Stored language xlc — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Lycian/ — no per-language page (below kaikki's
    # listing threshold); 47 records in the 2026-10-30 extraction (the xlc split of
    # the held raw dump). Dry parse through the house parser: 47 entries / 15 reflex
    # rows (15 etymon + 0 descendant), 0 glossless, 0 headwordless skips. None of
    # the records is form-of only. Route and license: the WiktionaryKaikki class
    # note.
    class WiktionaryXlc < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xlc",
        name: "Wiktionary Lycian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Lycian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Lycian.jsonl"
      LANG_CODE = "xlc"
      DICTIONARY_SLUG = "wiktionary-xlc"
      LANGUAGE = "xlc"
      TITLE = "Wiktionary — Lycian (kaikki.org extract)"
    end
  end
end
