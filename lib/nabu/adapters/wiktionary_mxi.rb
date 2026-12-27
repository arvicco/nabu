# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Mozarabic: English Wiktionary's Mozarabic entries from
    # kaikki.org's wiktextract extraction (the lang_code "mxi" split), on
    # the shared WiktionaryKaikki base — Mozarabic words written in Hebrew and
    # Arabic script, with their transliterations and Latin etymons.
    #
    # Stored language mxi — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Mozarabic/ — no per-language page (below
    # kaikki's listing threshold);
    # 75 records in the 2026-10-30 extraction (the mxi split of the
    # held raw dump).
    # Dry parse through the house parser: 75 entries / 126 reflex rows (72 etymon
    # + 54 descendant), 1 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryMxi < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mxi",
        name: "Wiktionary Mozarabic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Mozarabic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Mozarabic.jsonl"
      LANG_CODE = "mxi"
      DICTIONARY_SLUG = "wiktionary-mxi"
      LANGUAGE = "mxi"
      TITLE = "Wiktionary — Mozarabic (kaikki.org extract)"
    end
  end
end
