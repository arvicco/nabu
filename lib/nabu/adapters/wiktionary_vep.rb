# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Veps: English Wiktionary's Veps entries from kaikki.org's
    # wiktextract extraction (the lang_code "vep" split), on the shared
    # WiktionaryKaikki base — the library's first Veps dictionary: lemmas with
    # Proto-Finnic etymons.
    #
    # Stored language vep — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Veps/ — "2,137 distinct words"; 2,228
    # records in the 2026-10-30 extraction (the vep split of the held raw dump).
    # Dry parse through the house parser: 2,228 entries / 1,240 reflex rows
    # (1,239 etymon + 1 descendant), 2 glossless, 0 headwordless skips. Of the
    # records, 139 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryVep < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-vep",
        name: "Wiktionary Veps — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Veps/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Veps.jsonl"
      LANG_CODE = "vep"
      DICTIONARY_SLUG = "wiktionary-vep"
      LANGUAGE = "vep"
      TITLE = "Wiktionary — Veps (kaikki.org extract)"
    end
  end
end
