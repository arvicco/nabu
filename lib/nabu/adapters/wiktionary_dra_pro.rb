# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Dravidian: English Wiktionary's Proto-Dravidian entries from
    # kaikki.org's wiktextract extraction (the lang_code "dra-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Dravidian reconstruction shelf:
    # reconstructed headwords with descendant trees into South, Central and North
    # Dravidian (Tamil, Malayalam and Telugu among them).
    #
    # Stored language dra-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Dravidian/ — no per-language page (404: below
    # kaikki's listing threshold); 389 records in the 2026-10-30 extraction (the
    # dra-pro split of the held raw dump). Dry parse through the house parser:
    # 389 entries / 5147 reflex rows (0 etymon + 5147 descendant), 1 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryDraPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-dra-pro",
        name: "Wiktionary Proto-Dravidian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Dravidian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoDravidian.jsonl"
      LANG_CODE = "dra-pro"
      DICTIONARY_SLUG = "wiktionary-dra-pro"
      LANGUAGE = "dra-pro"
      TITLE = "Wiktionary — Proto-Dravidian (kaikki.org extract)"
    end
  end
end
