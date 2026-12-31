# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-South Dravidian I: English Wiktionary's Proto-South Dravidian I entries from
    # kaikki.org's wiktextract extraction (the lang_code "dra-sdo-pro" split), on the shared
    # WiktionaryKaikki base — a Proto-South Dravidian I reconstruction shelf: reconstructed
    # headwords with descendant trees into Tamil, Malayalam, Kannada, Tulu, Kodava, Toda and Kota,
    # with the South-Central cognates (Telugu, Gondi, Kuvi) beside them.
    #
    # Stored language dra-sdo-pro — Wiktionary's code, verbatim; it reaches dra-sdo:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-South%20Dravidian%20I/ — below kaikki's listing threshold
    # (no shelf this small has a per-language page; not requested); 100 records in the 2026-10-30
    # extraction (the dra-sdo-pro split of the held raw dump). Dry parse through the house parser:
    # 100 entries / 1,056 reflex rows (4 etymon + 1,052 descendant), 0 glossless, 0 headwordless
    # skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryDraSdoPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-dra-sdo-pro",
        name: "Wiktionary Proto-South Dravidian I — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-South%20Dravidian%20I/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSouthDravidianI.jsonl"
      LANG_CODE = "dra-sdo-pro"
      DICTIONARY_SLUG = "wiktionary-dra-sdo-pro"
      LANGUAGE = "dra-sdo-pro"
      TITLE = "Wiktionary — Proto-South Dravidian I (kaikki.org extract)"
    end
  end
end
