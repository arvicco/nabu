# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old English: English Wiktionary's Old English entries from
    # kaikki.org's wiktextract extraction (the lang_code "ang" split), on the
    # shared WiktionaryKaikki base — the second Old English dictionary beside
    # Bosworth–Toller: Wiktionary's lemmas and inflected forms with Proto-West
    # Germanic and Proto-Germanic etymons and descendant trees into Middle
    # English, Scots and English.
    #
    # Stored language ang (639-3, the registry anchor; the bosworth-toller and
    # ycoe tag).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20English/ — "66,074 distinct words";
    # 68,904 records in the 2026-10-30 extraction (the per-language file,
    # 140,580,442 B). Census through the house parser: 68,904 entries /
    # 114,644 reflex rows (10,819 etymon + 103,825 descendant) / 12 glossless
    # / 0 headwordless skips. Route and license: the WiktionaryKaikki class
    # note.
    class WiktionaryAng < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ang",
        name: "Wiktionary Old English — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20English/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldEnglish.jsonl"
      LANG_CODE = "ang"
      DICTIONARY_SLUG = "wiktionary-ang"
      LANGUAGE = "ang"
      TITLE = "Wiktionary — Old English (kaikki.org extract)"
    end
  end
end
