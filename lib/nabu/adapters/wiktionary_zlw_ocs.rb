# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Czech: English Wiktionary's Old Czech entries from
    # kaikki.org's wiktextract extraction (the lang_code "zlw-ocs" split), on
    # the shared WiktionaryKaikki base — the library's first Old Czech
    # dictionary: lemmas with Proto-Slavic etymons and descendant trees into
    # Czech, Kashubian and Polish.
    #
    # Stored language zlw-ocs — Wiktionary's own code, verbatim (no ISO code).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Czech/ — "4,207 distinct words";
    # 4,305 records in the 2026-10-30 extraction (the per-language file,
    # 21,707,687 B). Census through the house parser: 4,305 entries / 2,936
    # reflex rows (281 etymon + 2,655 descendant) / 8 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryZlwOcs < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-zlw-ocs",
        name: "Wiktionary Old Czech — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Czech/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldCzech.jsonl"
      LANG_CODE = "zlw-ocs"
      DICTIONARY_SLUG = "wiktionary-zlw-ocs"
      LANGUAGE = "zlw-ocs"
      TITLE = "Wiktionary — Old Czech (kaikki.org extract)"
    end
  end
end
