# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Brythonic: English Wiktionary's Proto-Brythonic entries
    # from kaikki.org's wiktextract extraction (the lang_code "cel-bry-pro"
    # split), on the shared WiktionaryKaikki base — the library's first
    # Proto-Brythonic reconstruction shelf: reconstructed headwords with
    # Proto-Celtic, PIE and Latin etymons and descendant trees into Old
    # Breton, Middle Welsh, Welsh, Breton, Cornish and Cumbric.
    #
    # Stored language cel-bry-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Brythonic/ — "723 distinct words";
    # 741 records in the 2026-10-30 extraction (the per-language file,
    # 1,566,475 B). Census through the house parser: 741 entries / 5,829
    # reflex rows (867 etymon + 4,962 descendant) / 0 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryCelBryPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cel-bry-pro",
        name: "Wiktionary Proto-Brythonic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Brythonic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoBrythonic.jsonl"
      LANG_CODE = "cel-bry-pro"
      DICTIONARY_SLUG = "wiktionary-cel-bry-pro"
      LANGUAGE = "cel-bry-pro"
      TITLE = "Wiktionary — Proto-Brythonic (kaikki.org extract)"
    end
  end
end
