# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Pumpokol: English Wiktionary's Pumpokol entries from
    # kaikki.org's wiktextract extraction (the lang_code "xpm" split), on the
    # shared WiktionaryKaikki base — the library's first Pumpokol dictionary
    # rows: an extinct Yeniseian language known from eighteenth-century
    # wordlists.
    #
    # Stored language xpm — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Pumpokol/ — no per-language page (below
    # kaikki's listing threshold); 141 records in the 2026-10-30 extraction (the
    # xpm split of the held raw dump). Dry parse through the house parser: 141
    # entries / 90 reflex rows (90 etymon + 0 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryXpm < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xpm",
        name: "Wiktionary Pumpokol — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Pumpokol/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Pumpokol.jsonl"
      LANG_CODE = "xpm"
      DICTIONARY_SLUG = "wiktionary-xpm"
      LANGUAGE = "xpm"
      TITLE = "Wiktionary — Pumpokol (kaikki.org extract)"
    end
  end
end
