# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Slovak: English Wiktionary's Old Slovak entries from
    # kaikki.org's wiktextract extraction (the lang_code "zlw-osk" split), on
    # the shared WiktionaryKaikki base — the library's first Old Slovak
    # dictionary: lemmas with Proto-Slavic and Hungarian etymons and
    # descendant trees into Slovak.
    #
    # Stored language zlw-osk — Wiktionary's own code, verbatim (no ISO code).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Slovak/ — "505 distinct words"; 517
    # records in the 2026-10-30 extraction (the per-language file, 1,857,222
    # B). Census through the house parser: 517 entries / 310 reflex rows (58
    # etymon + 252 descendant) / 0 glossless / 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryZlwOsk < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-zlw-osk",
        name: "Wiktionary Old Slovak — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Slovak/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldSlovak.jsonl"
      LANG_CODE = "zlw-osk"
      DICTIONARY_SLUG = "wiktionary-zlw-osk"
      LANGUAGE = "zlw-osk"
      TITLE = "Wiktionary — Old Slovak (kaikki.org extract)"
    end
  end
end
