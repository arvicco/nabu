# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Minaean: English Wiktionary's Minaean entries from
    # kaikki.org's wiktextract extraction (the lang_code "inm" split), on
    # the shared WiktionaryKaikki base — Minaic words of the South Arabian
    # inscriptions with Proto-Semitic etymons.
    #
    # Stored language inm — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Minaean/ — no per-language page (404: below
    # kaikki's listing threshold); 20 records in the 2026-10-30 extraction (the
    # inm split of the held raw dump).
    # Dry parse through the house parser: 20 entries / 14 reflex rows (14
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryInm < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-inm",
        name: "Wiktionary Minaean — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Minaean/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Minaean.jsonl"
      LANG_CODE = "inm"
      DICTIONARY_SLUG = "wiktionary-inm"
      LANGUAGE = "inm"
      TITLE = "Wiktionary — Minaean (kaikki.org extract)"
    end
  end
end
