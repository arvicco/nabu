# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Polabian: English Wiktionary's Polabian entries from kaikki.org's
    # wiktextract extraction (the lang_code "pox" split), on the shared
    # WiktionaryKaikki base — the library's first Polabian dictionary: the
    # vocabulary of the Slavic language of the Wendland, recorded 1650–1756, with
    # Proto-Slavic etymons and the Low German loans.
    #
    # Stored language pox — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Polabian/ — "606 distinct words"; 613 records in
    # the 2026-10-30 extraction (the pox split of the held raw dump). Dry parse
    # through the house parser: 613 entries / 234 reflex rows (233 etymon + 1
    # descendant), 1 glossless, 0 headwordless skips. Of the records, 27 are form-of
    # only (every sense an inflected-form pointer); the family rule loads them as
    # entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryPox < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-pox",
        name: "Wiktionary Polabian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Polabian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Polabian.jsonl"
      LANG_CODE = "pox"
      DICTIONARY_SLUG = "wiktionary-pox"
      LANGUAGE = "pox"
      TITLE = "Wiktionary — Polabian (kaikki.org extract)"
    end
  end
end
