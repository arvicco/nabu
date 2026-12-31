# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Mari: English Wiktionary's Proto-Mari entries from kaikki.org's wiktextract
    # extraction (the lang_code "chm-pro" split), on the shared WiktionaryKaikki base — a Proto-Mari
    # reconstruction shelf: reconstructed headwords with descendant trees into Eastern (Meadow) and
    # Western (Hill) Mari.
    #
    # Stored language chm-pro — Wiktionary's code, verbatim; it reaches chm:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Mari/ — below kaikki's listing threshold (no shelf this
    # small has a per-language page; not requested); 99 records in the 2026-10-30 extraction (the
    # chm-pro split of the held raw dump). Dry parse through the house parser: 99 entries / 298
    # reflex rows (95 etymon + 203 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryChmPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-chm-pro",
        name: "Wiktionary Proto-Mari — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Mari/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMari.jsonl"
      LANG_CODE = "chm-pro"
      DICTIONARY_SLUG = "wiktionary-chm-pro"
      LANGUAGE = "chm-pro"
      TITLE = "Wiktionary — Proto-Mari (kaikki.org extract)"
    end
  end
end
