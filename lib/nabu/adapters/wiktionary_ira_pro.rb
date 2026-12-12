# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Iranian: English Wiktionary's Proto-Iranian entries
    # from kaikki.org's wiktextract extraction (the lang_code "ira-pro"
    # split), on the shared WiktionaryKaikki base — a Proto-Iranian
    # reconstruction shelf: reconstructed headwords with Proto-Indo-Iranian
    # and PIE etymons and descendant trees into Avestan, Old Persian, Middle
    # Persian, Sogdian, Persian and Kurdish.
    #
    # Stored language ira-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Iranian/ — "401 distinct words"; 415
    # records in the 2026-10-30 extraction (the per-language file, 2,746,452
    # B). Census through the house parser: 415 entries / 10,443 reflex rows
    # (531 etymon + 9,912 descendant) / 1 glossless / 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryIraPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ira-pro",
        name: "Wiktionary Proto-Iranian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Iranian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoIranian.jsonl"
      LANG_CODE = "ira-pro"
      DICTIONARY_SLUG = "wiktionary-ira-pro"
      LANGUAGE = "ira-pro"
      TITLE = "Wiktionary — Proto-Iranian (kaikki.org extract)"
    end
  end
end
