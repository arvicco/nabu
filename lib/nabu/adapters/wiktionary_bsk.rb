# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Burushaski: English Wiktionary's Burushaski entries from
    # kaikki.org's wiktextract extraction (the lang_code "bsk" split), on the
    # shared WiktionaryKaikki base — the library's first Burushaski dictionary
    # rows: a modern lexicon of the isolate of Hunza, Nagar and Yasin.
    #
    # Stored language bsk — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Burushaski/ — no per-language page (below
    # kaikki's listing threshold); 353 records in the 2026-10-30 extraction (the
    # bsk split of the held raw dump). Dry parse through the house parser: 353
    # entries / 29 reflex rows (28 etymon + 1 descendant), 0 glossless, 0
    # headwordless skips. Of the records, 4 are form-of only (every sense an
    # inflected-form pointer); the family rule loads them as entries. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryBsk < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-bsk",
        name: "Wiktionary Burushaski — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Burushaski/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Burushaski.jsonl"
      LANG_CODE = "bsk"
      DICTIONARY_SLUG = "wiktionary-bsk"
      LANGUAGE = "bsk"
      TITLE = "Wiktionary — Burushaski (kaikki.org extract)"
    end
  end
end
