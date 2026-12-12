# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Manx: English Wiktionary's Manx entries from kaikki.org's
    # wiktextract extraction (the lang_code "gv" split), on the shared
    # WiktionaryKaikki base — the library's first Manx dictionary: lemmas with
    # Old and Middle Irish, Proto-Celtic and PIE etymons.
    #
    # Stored language glv (639-3; the registry anchors gv, glv aliasing
    # there).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Manx/ — "3,199 distinct words"; 3,627
    # records in the 2026-10-30 extraction (the per-language file, 6,040,959
    # B). Census through the house parser: 3,627 entries / 2,289 reflex rows
    # (2,287 etymon + 2 descendant) / 0 glossless / 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryGv < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-gv",
        name: "Wiktionary Manx — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Manx/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Manx.jsonl"
      LANG_CODE = "gv"
      DICTIONARY_SLUG = "wiktionary-gv"
      LANGUAGE = "glv"
      TITLE = "Wiktionary — Manx (kaikki.org extract)"
    end
  end
end
