# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Scythian: English Wiktionary's Proto-Scythian entries from kaikki.org's
    # wiktextract extraction (the lang_code "xsc-pro" split), on the shared WiktionaryKaikki base —
    # a Proto-Scythian reconstruction shelf: reconstructed headwords with descendant trees into
    # Sarmatian, Alanic and Ossetian, Saka (Khotanese, Tumshuqese) and Wakhi, with the Scythian
    # names in Ancient Greek.
    #
    # Stored language xsc-pro — Wiktionary's code, verbatim; it reaches xsc:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Scythian/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 62 records in the 2026-10-30 extraction
    # (the xsc-pro split of the held raw dump). Dry parse through the house parser: 62 entries / 497
    # reflex rows (75 etymon + 422 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXscPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xsc-pro",
        name: "Wiktionary Proto-Scythian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Scythian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoScythian.jsonl"
      LANG_CODE = "xsc-pro"
      DICTIONARY_SLUG = "wiktionary-xsc-pro"
      LANGUAGE = "xsc-pro"
      TITLE = "Wiktionary — Proto-Scythian (kaikki.org extract)"
    end
  end
end
