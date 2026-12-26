# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Algonquian: English Wiktionary's Proto-Algonquian entries from
    # kaikki.org's wiktextract extraction (the lang_code "alg-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Algonquian reconstruction shelf:
    # reconstructed headwords with descendant trees into the Central, Eastern and
    # Plains Algonquian languages.
    #
    # Stored language alg-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Algonquian/ — no per-language page (404: below
    # kaikki's listing threshold); 309 records in the 2026-10-30 extraction (the
    # alg-pro split of the held raw dump). Dry parse through the house parser:
    # 309 entries / 2877 reflex rows (27 etymon + 2850 descendant), 1 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryAlgPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-alg-pro",
        name: "Wiktionary Proto-Algonquian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Algonquian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoAlgonquian.jsonl"
      LANG_CODE = "alg-pro"
      DICTIONARY_SLUG = "wiktionary-alg-pro"
      LANGUAGE = "alg-pro"
      TITLE = "Wiktionary — Proto-Algonquian (kaikki.org extract)"
    end
  end
end
