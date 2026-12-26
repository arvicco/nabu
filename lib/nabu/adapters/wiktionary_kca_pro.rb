# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Khanty: English Wiktionary's Proto-Khanty entries from
    # kaikki.org's wiktextract extraction (the lang_code "kca-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Khanty reconstruction shelf:
    # reconstructed headwords with descendant trees into Eastern, Northern and
    # Southern Khanty.
    #
    # Stored language kca-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Khanty/ — no per-language page (404: below
    # kaikki's listing threshold); 126 records in the 2026-10-30 extraction (the
    # kca-pro split of the held raw dump). Dry parse through the house parser:
    # 126 entries / 1197 reflex rows (124 etymon + 1073 descendant), 0 glossless,
    # 0 headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryKcaPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-kca-pro",
        name: "Wiktionary Proto-Khanty — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Khanty/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoKhanty.jsonl"
      LANG_CODE = "kca-pro"
      DICTIONARY_SLUG = "wiktionary-kca-pro"
      LANGUAGE = "kca-pro"
      TITLE = "Wiktionary — Proto-Khanty (kaikki.org extract)"
    end
  end
end
