# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Southern Yukaghir: English Wiktionary's Southern Yukaghir
    # entries from kaikki.org's wiktextract extraction (the lang_code "yux"
    # split), on the shared WiktionaryKaikki base — the library's first Kolyma
    # (Southern) Yukaghir dictionary rows: a modern lexicon of a Siberian
    # language, with Proto-Yukaghir etymons.
    #
    # Stored language yux — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Southern%20Yukaghir/ — no per-language page
    # (below kaikki's listing threshold); 289 records in the 2026-10-30
    # extraction (the yux split of the held raw dump). Dry parse through the
    # house parser: 289 entries / 178 reflex rows (177 etymon + 1 descendant), 0
    # glossless, 0 headwordless skips. Of the records, 6 are form-of only (every
    # sense an inflected-form pointer); the family rule loads them as entries.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryYux < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-yux",
        name: "Wiktionary Southern Yukaghir — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Southern%20Yukaghir/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-SouthernYukaghir.jsonl"
      LANG_CODE = "yux"
      DICTIONARY_SLUG = "wiktionary-yux"
      LANGUAGE = "yux"
      TITLE = "Wiktionary — Southern Yukaghir (kaikki.org extract)"
    end
  end
end
