# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Middle Mongol: English Wiktionary's Middle Mongol entries from
    # kaikki.org's wiktextract extraction (the lang_code "xng" split), on the shared
    # WiktionaryKaikki base — the library's first Middle Mongol dictionary rows:
    # lemmas of the Secret History era in 'Phags-pa, Uyghur-Mongolian,
    # Chinese-transcription and Arabic-script spellings, with Proto-Mongolic etymons
    # and descendant trees into the modern Mongolic languages.
    #
    # Stored language xng — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Middle%20Mongol/ — no per-language page (below
    # kaikki's listing threshold); 397 records in the 2026-10-30 extraction (the xng
    # split of the held raw dump). Dry parse through the house parser: 397 entries /
    # 1,188 reflex rows (113 etymon + 1,075 descendant), 0 glossless, 0 headwordless
    # skips. Of the records, 7 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryXng < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xng",
        name: "Wiktionary Middle Mongol — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Middle%20Mongol/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-MiddleMongol.jsonl"
      LANG_CODE = "xng"
      DICTIONARY_SLUG = "wiktionary-xng"
      LANGUAGE = "xng"
      TITLE = "Wiktionary — Middle Mongol (kaikki.org extract)"
    end
  end
end
