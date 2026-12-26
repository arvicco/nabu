# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Middle Cornish: English Wiktionary's Middle Cornish
    # entries from kaikki.org's wiktextract extraction (the lang_code
    # "cnx" split), on the shared WiktionaryKaikki base — Middle Cornish
    # words with Proto-Brythonic etymons and descendants into Cornish.
    #
    # Stored language cnx — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Middle%20Cornish/ — no per-language page (404: below
    # kaikki's listing threshold); 7 records in the 2026-10-30 extraction (the
    # cnx split of the held raw dump).
    # Dry parse through the house parser: 7 entries / 16 reflex rows (11
    # etymon + 5 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryCnx < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cnx",
        name: "Wiktionary Middle Cornish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Middle%20Cornish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-MiddleCornish.jsonl"
      LANG_CODE = "cnx"
      DICTIONARY_SLUG = "wiktionary-cnx"
      LANGUAGE = "cnx"
      TITLE = "Wiktionary — Middle Cornish (kaikki.org extract)"
    end
  end
end
