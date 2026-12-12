# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Sami: English Wiktionary's Proto-Sami entries from
    # kaikki.org's wiktextract extraction (the lang_code "smi-pro" split), on
    # the shared WiktionaryKaikki base — the library's first Proto-Samic
    # reconstruction shelf: reconstructed headwords with Proto-Uralic,
    # Proto-Finnic and Germanic loan etymons and descendant trees into the
    # nine Sámi languages.
    #
    # Stored language smi-pro — Wiktionary's code, verbatim (kaikki's page
    # title is "Proto-Sami").
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Sami/ — "1,830 distinct words";
    # 1,839 records in the 2026-10-30 extraction (the per-language file,
    # 4,661,659 B). Census through the house parser: 1,839 entries / 12,830
    # reflex rows (978 etymon + 11,852 descendant) / 37 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionarySmiPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-smi-pro",
        name: "Wiktionary Proto-Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSami.jsonl"
      LANG_CODE = "smi-pro"
      DICTIONARY_SLUG = "wiktionary-smi-pro"
      LANGUAGE = "smi-pro"
      TITLE = "Wiktionary — Proto-Sami (kaikki.org extract)"
    end
  end
end
