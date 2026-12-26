# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Albanian: English Wiktionary's Proto-Albanian entries from
    # kaikki.org's wiktextract extraction (the lang_code "sqj-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Albanian reconstruction shelf:
    # reconstructed headwords with descendant trees into Albanian and its
    # dialects, beside the Balkan loans Wiktionary cites.
    #
    # Stored language sqj-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Albanian/ — no per-language page (404: below
    # kaikki's listing threshold); 214 records in the 2026-10-30 extraction (the
    # sqj-pro split of the held raw dump). Dry parse through the house parser:
    # 214 entries / 570 reflex rows (185 etymon + 385 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionarySqjPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sqj-pro",
        name: "Wiktionary Proto-Albanian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Albanian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoAlbanian.jsonl"
      LANG_CODE = "sqj-pro"
      DICTIONARY_SLUG = "wiktionary-sqj-pro"
      LANGUAGE = "sqj-pro"
      TITLE = "Wiktionary — Proto-Albanian (kaikki.org extract)"
    end
  end
end
