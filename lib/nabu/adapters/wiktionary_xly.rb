# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Elymian: English Wiktionary's Elymian entries from
    # kaikki.org's wiktextract extraction (the lang_code "xly" split), on
    # the shared WiktionaryKaikki base — Elymian words and names of the
    # Sicilian inscriptions and coin legends.
    #
    # Stored language xly — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Elymian/ — no per-language page (404: below
    # kaikki's listing threshold); 8 records in the 2026-10-30 extraction (the
    # xly split of the held raw dump).
    # Dry parse through the house parser: 8 entries / 4 reflex rows (3
    # etymon + 1 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXly < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xly",
        name: "Wiktionary Elymian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Elymian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Elymian.jsonl"
      LANG_CODE = "xly"
      DICTIONARY_SLUG = "wiktionary-xly"
      LANGUAGE = "xly"
      TITLE = "Wiktionary — Elymian (kaikki.org extract)"
    end
  end
end
