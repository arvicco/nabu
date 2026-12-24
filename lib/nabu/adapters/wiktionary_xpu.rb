# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Punic: English Wiktionary's Punic entries from kaikki.org's
    # wiktextract extraction (the lang_code "xpu" split), on the shared
    # WiktionaryKaikki base — the library's first Punic dictionary rows: lemmas of
    # the western Phoenician inscriptions with Phoenician and Proto-Semitic etymons.
    #
    # Stored language xpu — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Punic/ — no per-language page (below kaikki's
    # listing threshold); 119 records in the 2026-10-30 extraction (the xpu split of
    # the held raw dump). Dry parse through the house parser: 119 entries / 163
    # reflex rows (107 etymon + 56 descendant), 0 glossless, 0 headwordless skips.
    # Of the records, 3 are form-of only (every sense an inflected-form pointer);
    # the family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryXpu < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xpu",
        name: "Wiktionary Punic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Punic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Punic.jsonl"
      LANG_CODE = "xpu"
      DICTIONARY_SLUG = "wiktionary-xpu"
      LANGUAGE = "xpu"
      TITLE = "Wiktionary — Punic (kaikki.org extract)"
    end
  end
end
