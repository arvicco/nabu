# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Tupi: English Wiktionary's Old Tupi entries from
    # kaikki.org's wiktextract extraction (the lang_code "tpw" split), on the
    # shared WiktionaryKaikki base — the library's first Old Tupi (Tupinambá)
    # dictionary: lemmas with Proto-Tupi-Guarani and Proto-Tupian etymons and
    # descendant trees into Nheengatu and Brazilian Portuguese.
    #
    # Stored language tpw (639-3, Wiktionary's code for Old Tupi).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Tupi/ — "1,311 distinct words";
    # 1,563 records in the 2026-10-30 extraction (the per-language file,
    # 5,572,284 B). Census through the house parser: 1,563 entries / 2,448
    # reflex rows (364 etymon + 2,084 descendant) / 2 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryTpw < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-tpw",
        name: "Wiktionary Old Tupi — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Tupi/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldTupi.jsonl"
      LANG_CODE = "tpw"
      DICTIONARY_SLUG = "wiktionary-tpw"
      LANGUAGE = "tpw"
      TITLE = "Wiktionary — Old Tupi (kaikki.org extract)"
    end
  end
end
