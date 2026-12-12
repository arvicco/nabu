# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Persian: English Wiktionary's Old Persian entries from
    # kaikki.org's wiktextract extraction (the lang_code "peo" split), on the
    # shared WiktionaryKaikki base — an Old Persian dictionary in cuneiform:
    # lemmas of the Achaemenid royal inscriptions with Proto-Iranian,
    # Indo-Iranian and Median etymons and descendant trees into Middle
    # Persian, Persian and the Akkadian/Elamite/Greek renderings.
    #
    # Stored language peo (639-3, the registry anchor).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Persian/ — "572 distinct words"; 587
    # records in the 2026-10-30 extraction (the per-language file, 1,748,310
    # B). Census through the house parser: 587 entries / 4,593 reflex rows
    # (498 etymon + 4,095 descendant) / 0 glossless / 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryPeo < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-peo",
        name: "Wiktionary Old Persian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Persian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldPersian.jsonl"
      LANG_CODE = "peo"
      DICTIONARY_SLUG = "wiktionary-peo"
      LANGUAGE = "peo"
      TITLE = "Wiktionary — Old Persian (kaikki.org extract)"
    end
  end
end
