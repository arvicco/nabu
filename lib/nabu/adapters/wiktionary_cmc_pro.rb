# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Chamic: English Wiktionary's Proto-Chamic entries from kaikki.org's
    # wiktextract extraction (the lang_code "cmc-pro" split), on the shared WiktionaryKaikki base —
    # a Proto-Chamic reconstruction shelf: reconstructed headwords with descendant trees into
    # Acehnese, Tsat, Eastern and Western Cham, Jarai, Rade, Chru, Roglai and Haroi.
    #
    # Stored language cmc-pro — Wiktionary's code, verbatim; it reaches cmc:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Chamic/ — below kaikki's listing threshold (no shelf this
    # small has a per-language page; not requested); 63 records in the 2026-10-30 extraction (the
    # cmc-pro split of the held raw dump). Dry parse through the house parser: 63 entries / 325
    # reflex rows (8 etymon + 317 descendant), 0 glossless, 0 headwordless skips. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionaryCmcPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cmc-pro",
        name: "Wiktionary Proto-Chamic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Chamic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoChamic.jsonl"
      LANG_CODE = "cmc-pro"
      DICTIONARY_SLUG = "wiktionary-cmc-pro"
      LANGUAGE = "cmc-pro"
      TITLE = "Wiktionary — Proto-Chamic (kaikki.org extract)"
    end
  end
end
