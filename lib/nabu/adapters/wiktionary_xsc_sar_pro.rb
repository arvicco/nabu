# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Sarmatian: English Wiktionary's Proto-Sarmatian entries from kaikki.org's
    # wiktextract extraction (the lang_code "xsc-sar-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Sarmatian reconstruction shelf: reconstructed headwords with descendant trees
    # into Alanic and Ossetian (Iron, Digor), with the Sarmatian words and names in Greek, Latin,
    # Armenian and Slavic.
    #
    # Stored language xsc-sar-pro — Wiktionary's code, verbatim; it reaches xsc-sar:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Sarmatian/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 19 records in the 2026-10-30 extraction
    # (the xsc-sar-pro split of the held raw dump). Dry parse through the house parser: 19 entries /
    # 98 reflex rows (36 etymon + 62 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXscSarPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xsc-sar-pro",
        name: "Wiktionary Proto-Sarmatian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Sarmatian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSarmatian.jsonl"
      LANG_CODE = "xsc-sar-pro"
      DICTIONARY_SLUG = "wiktionary-xsc-sar-pro"
      LANGUAGE = "xsc-sar-pro"
      TITLE = "Wiktionary — Proto-Sarmatian (kaikki.org extract)"
    end
  end
end
