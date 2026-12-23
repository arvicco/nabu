# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Bantu: English Wiktionary's Proto-Bantu entries from
    # kaikki.org's wiktextract extraction (the lang_code "bnt-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Bantu reconstruction shelf:
    # reconstructed roots with descendant trees into the Bantu languages.
    #
    # Stored language bnt-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Bantu/ — "649 distinct words"; 663
    # records in the 2026-10-30 extraction (the bnt-pro split of the held raw
    # dump). Dry parse through the house parser: 663 entries / 893 reflex rows
    # (62 etymon + 831 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 129 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryBntPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-bnt-pro",
        name: "Wiktionary Proto-Bantu — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Bantu/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoBantu.jsonl"
      LANG_CODE = "bnt-pro"
      DICTIONARY_SLUG = "wiktionary-bnt-pro"
      LANGUAGE = "bnt-pro"
      TITLE = "Wiktionary — Proto-Bantu (kaikki.org extract)"
    end
  end
end
