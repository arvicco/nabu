# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Bactrian: English Wiktionary's Bactrian entries from kaikki.org's
    # wiktextract extraction (the lang_code "xbc" split), on the shared
    # WiktionaryKaikki base — the library's first Bactrian dictionary rows: lemmas
    # of the Kushan and later documents with Proto-Iranian etymons.
    #
    # Stored language xbc — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Bactrian/ — no per-language page (below kaikki's
    # listing threshold); 168 records in the 2026-10-30 extraction (the xbc split of
    # the held raw dump). Dry parse through the house parser: 168 entries / 330
    # reflex rows (264 etymon + 66 descendant), 0 glossless, 0 headwordless skips.
    # Of the records, 5 are form-of only (every sense an inflected-form pointer);
    # the family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryXbc < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xbc",
        name: "Wiktionary Bactrian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Bactrian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Bactrian.jsonl"
      LANG_CODE = "xbc"
      DICTIONARY_SLUG = "wiktionary-xbc"
      LANGUAGE = "xbc"
      TITLE = "Wiktionary — Bactrian (kaikki.org extract)"
    end
  end
end
