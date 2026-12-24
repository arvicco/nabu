# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ume Sami: English Wiktionary's Ume Sami entries from kaikki.org's
    # wiktextract extraction (the lang_code "sju" split), on the shared
    # WiktionaryKaikki base — the library's first Ume Sámi dictionary: lemmas with
    # Proto-Samic etymons.
    #
    # Stored language sju — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Ume%20Sami/ — no per-language page (below
    # kaikki's listing threshold); 191 records in the 2026-10-30 extraction (the sju
    # split of the held raw dump). Dry parse through the house parser: 191 entries /
    # 119 reflex rows (119 etymon + 0 descendant), 2 glossless, 0 headwordless
    # skips. Of the records, 1 is form-of only (every sense an inflected-form
    # pointer); the family rule loads it as an entry. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionarySju < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sju",
        name: "Wiktionary Ume Sami — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ume%20Sami/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-UmeSami.jsonl"
      LANG_CODE = "sju"
      DICTIONARY_SLUG = "wiktionary-sju"
      LANGUAGE = "sju"
      TITLE = "Wiktionary — Ume Sami (kaikki.org extract)"
    end
  end
end
