# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-North Iroquoian: English Wiktionary's Proto-North Iroquoian entries from
    # kaikki.org's wiktextract extraction (the lang_code "iro-nor-pro" split), on the shared
    # WiktionaryKaikki base — a Proto-North Iroquoian reconstruction shelf: reconstructed headwords
    # with descendant trees into Mohawk, Oneida, Onondaga, Cayuga, Seneca, Tuscarora, Nottoway,
    # Wyandot and Laurentian.
    #
    # Stored language iro-nor-pro — Wiktionary's code, verbatim; it reaches iro-nor:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-North%20Iroquoian/ — below kaikki's listing threshold (no
    # shelf this small has a per-language page; not requested); 65 records in the 2026-10-30
    # extraction (the iro-nor-pro split of the held raw dump). Dry parse through the house parser:
    # 65 entries / 480 reflex rows (34 etymon + 446 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryIroNorPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-iro-nor-pro",
        name: "Wiktionary Proto-North Iroquoian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-North%20Iroquoian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoNorthIroquoian.jsonl"
      LANG_CODE = "iro-nor-pro"
      DICTIONARY_SLUG = "wiktionary-iro-nor-pro"
      LANGUAGE = "iro-nor-pro"
      TITLE = "Wiktionary — Proto-North Iroquoian (kaikki.org extract)"
    end
  end
end
