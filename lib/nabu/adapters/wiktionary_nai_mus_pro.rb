# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Muskogean: English Wiktionary's Proto-Muskogean entries from
    # kaikki.org's wiktextract extraction (the lang_code "nai-mus-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Muskogean reconstruction shelf:
    # reconstructed headwords with descendant trees into Choctaw, Chickasaw,
    # Creek, Koasati, Alabama and Mikasuki.
    #
    # Stored language nai-mus-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Muskogean/ — no per-language page (404: below
    # kaikki's listing threshold); 204 records in the 2026-10-30 extraction (the
    # nai-mus-pro split of the held raw dump). Dry parse through the house parser:
    # 204 entries / 1253 reflex rows (0 etymon + 1253 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryNaiMusPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-nai-mus-pro",
        name: "Wiktionary Proto-Muskogean — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Muskogean/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMuskogean.jsonl"
      LANG_CODE = "nai-mus-pro"
      DICTIONARY_SLUG = "wiktionary-nai-mus-pro"
      LANGUAGE = "nai-mus-pro"
      TITLE = "Wiktionary — Proto-Muskogean (kaikki.org extract)"
    end
  end
end
