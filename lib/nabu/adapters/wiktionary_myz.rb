# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Classical Mandaic: English Wiktionary's Classical Mandaic entries
    # from kaikki.org's wiktextract extraction (the lang_code "myz" split), on the
    # shared WiktionaryKaikki base — the library's first Classical Mandaic
    # dictionary rows: lemmas with Aramaic etymons.
    #
    # Stored language myz — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Classical%20Mandaic/ — no per-language page
    # (below kaikki's listing threshold); 174 records in the 2026-10-30 extraction
    # (the myz split of the held raw dump). Dry parse through the house parser: 174
    # entries / 42 reflex rows (36 etymon + 6 descendant), 0 glossless, 0
    # headwordless skips. Of the records, 1 is form-of only (every sense an
    # inflected-form pointer); the family rule loads it as an entry. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryMyz < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-myz",
        name: "Wiktionary Classical Mandaic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Classical%20Mandaic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ClassicalMandaic.jsonl"
      LANG_CODE = "myz"
      DICTIONARY_SLUG = "wiktionary-myz"
      LANGUAGE = "myz"
      TITLE = "Wiktionary — Classical Mandaic (kaikki.org extract)"
    end
  end
end
