# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Basque: English Wiktionary's Proto-Basque entries from
    # kaikki.org's wiktextract extraction (the lang_code "euq-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Basque reconstruction shelf:
    # reconstructed headwords with descendant trees into Basque, beside the
    # Latin and Iberian comparanda Wiktionary cites.
    #
    # Stored language euq-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Basque/ — no per-language page (below
    # kaikki's listing threshold); 230 records in the 2026-10-30 extraction (the
    # euq-pro split of the held raw dump). Dry parse through the house parser:
    # 230 entries / 362 reflex rows (21 etymon + 341 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryEuqPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-euq-pro",
        name: "Wiktionary Proto-Basque — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Basque/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoBasque.jsonl"
      LANG_CODE = "euq-pro"
      DICTIONARY_SLUG = "wiktionary-euq-pro"
      LANGUAGE = "euq-pro"
      TITLE = "Wiktionary — Proto-Basque (kaikki.org extract)"
    end
  end
end
