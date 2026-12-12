# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Uralic: English Wiktionary's Proto-Uralic entries from
    # kaikki.org's wiktextract extraction (the lang_code "urj-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Uralic reconstruction shelf:
    # reconstructed headwords with descendant trees into Proto-Finnic,
    # Proto-Samic, Proto-Mordvinic, Hungarian and the Samoyed reconstructions,
    # and Indo-Iranian loan etymons.
    #
    # Stored language urj-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Uralic/ — "651 distinct words"; 672
    # records in the 2026-10-30 extraction (the per-language file, 1,086,009
    # B). Census through the house parser: 672 entries / 5,034 reflex rows (48
    # etymon + 4,986 descendant) / 0 glossless / 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionaryUrjPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-urj-pro",
        name: "Wiktionary Proto-Uralic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Uralic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoUralic.jsonl"
      LANG_CODE = "urj-pro"
      DICTIONARY_SLUG = "wiktionary-urj-pro"
      LANGUAGE = "urj-pro"
      TITLE = "Wiktionary — Proto-Uralic (kaikki.org extract)"
    end
  end
end
