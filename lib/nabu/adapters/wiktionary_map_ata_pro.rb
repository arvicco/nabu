# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Atayalic: English Wiktionary's Proto-Atayalic entries from kaikki.org's
    # wiktextract extraction (the lang_code "map-ata-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Atayalic reconstruction shelf: reconstructed headwords with descendant trees
    # into Atayal and Seediq (Taroko) of northern Taiwan.
    #
    # Stored language map-ata-pro — Wiktionary's code, verbatim; it reaches map-ata:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Atayalic/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 73 records in the 2026-10-30 extraction
    # (the map-ata-pro split of the held raw dump). Dry parse through the house parser: 73 entries /
    # 107 reflex rows (0 etymon + 107 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryMapAtaPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-map-ata-pro",
        name: "Wiktionary Proto-Atayalic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Atayalic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoAtayalic.jsonl"
      LANG_CODE = "map-ata-pro"
      DICTIONARY_SLUG = "wiktionary-map-ata-pro"
      LANGUAGE = "map-ata-pro"
      TITLE = "Wiktionary — Proto-Atayalic (kaikki.org extract)"
    end
  end
end
