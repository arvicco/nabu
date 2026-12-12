# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Japonic: English Wiktionary's Proto-Japonic entries
    # from kaikki.org's wiktextract extraction (the lang_code "jpx-pro"
    # split), on the shared WiktionaryKaikki base — a Proto-Japonic
    # reconstruction shelf: reconstructed headwords with descendant trees into
    # Old Japanese (the wiktionary-ojp crosswalk), Japanese and the Ryukyuan
    # languages.
    #
    # Stored language jpx-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Japonic/ — "429 distinct words"; 470
    # records in the 2026-10-30 extraction (the per-language file, 1,241,168
    # B). Census through the house parser: 470 entries / 9,349 reflex rows (2
    # etymon + 9,347 descendant) / 0 glossless / 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionaryJpxPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-jpx-pro",
        name: "Wiktionary Proto-Japonic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Japonic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoJaponic.jsonl"
      LANG_CODE = "jpx-pro"
      DICTIONARY_SLUG = "wiktionary-jpx-pro"
      LANGUAGE = "jpx-pro"
      TITLE = "Wiktionary — Proto-Japonic (kaikki.org extract)"
    end
  end
end
