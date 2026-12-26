# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Burmese: English Wiktionary's Old Burmese entries
    # from kaikki.org's wiktextract extraction (the lang_code "obr"
    # split), on the shared WiktionaryKaikki base — Old Burmese words of
    # the inscriptions with Proto-Sino-Tibetan etymons and descendants
    # into Burmese.
    #
    # Stored language obr — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20Burmese/ — no per-language page (404: below
    # kaikki's listing threshold); 11 records in the 2026-10-30 extraction (the
    # obr split of the held raw dump).
    # Dry parse through the house parser: 11 entries / 10 reflex rows (8
    # etymon + 2 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryObr < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-obr",
        name: "Wiktionary Old Burmese — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Burmese/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldBurmese.jsonl"
      LANG_CODE = "obr"
      DICTIONARY_SLUG = "wiktionary-obr"
      LANGUAGE = "obr"
      TITLE = "Wiktionary — Old Burmese (kaikki.org extract)"
    end
  end
end
