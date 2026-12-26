# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Classical Gaelic: English Wiktionary's Classical Gaelic
    # entries from kaikki.org's wiktextract extraction (the lang_code
    # "ghc" split), on the shared WiktionaryKaikki base — the standard
    # literary language of the Irish and Scottish bardic schools, with Old
    # and Middle Irish etymons.
    #
    # Stored language ghc — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Classical%20Gaelic/ — no per-language page (404: below
    # kaikki's listing threshold); 32 records in the 2026-10-30 extraction (the
    # ghc split of the held raw dump).
    # Dry parse through the house parser: 32 entries / 22 reflex rows (18
    # etymon + 4 descendant), 0 glossless, 13 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryGhc < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ghc",
        name: "Wiktionary Classical Gaelic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Classical%20Gaelic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ClassicalGaelic.jsonl"
      LANG_CODE = "ghc"
      DICTIONARY_SLUG = "wiktionary-ghc"
      LANGUAGE = "ghc"
      TITLE = "Wiktionary — Classical Gaelic (kaikki.org extract)"
    end
  end
end
