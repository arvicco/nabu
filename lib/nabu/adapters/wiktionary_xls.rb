# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Lusitanian: English Wiktionary's Lusitanian entries from
    # kaikki.org's wiktextract extraction (the lang_code "xls" split), on
    # the shared WiktionaryKaikki base — Lusitanian words of the few
    # inscriptions, with Proto-Indo-European etymons.
    #
    # Stored language xls — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Lusitanian/ — no per-language page (404: below
    # kaikki's listing threshold); 7 records in the 2026-10-30 extraction (the
    # xls split of the held raw dump).
    # Dry parse through the house parser: 7 entries / 7 reflex rows (7
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXls < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xls",
        name: "Wiktionary Lusitanian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Lusitanian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Lusitanian.jsonl"
      LANG_CODE = "xls"
      DICTIONARY_SLUG = "wiktionary-xls"
      LANGUAGE = "xls"
      TITLE = "Wiktionary — Lusitanian (kaikki.org extract)"
    end
  end
end
