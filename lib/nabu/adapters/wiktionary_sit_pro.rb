# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Sino-Tibetan: English Wiktionary's Proto-Sino-Tibetan
    # entries from kaikki.org's wiktextract extraction (the lang_code "sit-pro"
    # split), on the shared WiktionaryKaikki base — a Proto-Sino-Tibetan
    # reconstruction shelf: reconstructed roots with descendant trees into Old
    # Chinese, Tibetan, Burmese and the other branches.
    #
    # Stored language sit-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Sino-Tibetan/ — "368 distinct words";
    # 389 records in the 2026-10-30 extraction (the sit-pro split of the held
    # raw dump). Dry parse through the house parser: 389 entries / 6,969 reflex
    # rows (1 etymon + 6,968 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionarySitPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sit-pro",
        name: "Wiktionary Proto-Sino-Tibetan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Sino-Tibetan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSinoTibetan.jsonl"
      LANG_CODE = "sit-pro"
      DICTIONARY_SLUG = "wiktionary-sit-pro"
      LANGUAGE = "sit-pro"
      TITLE = "Wiktionary — Proto-Sino-Tibetan (kaikki.org extract)"
    end
  end
end
