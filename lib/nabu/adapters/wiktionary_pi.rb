# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Pali: English Wiktionary's Pali entries from kaikki.org's
    # wiktextract extraction (the lang_code "pi" split), on the shared
    # WiktionaryKaikki base — a Pali dictionary of Wiktionary's lemmas with
    # Sanskrit etymons and descendant trees into Thai, Khmer, Burmese and Lao
    # — and headwords in the several scripts Pali is written in.
    #
    # Stored language pli (639-3, the dpd tag; Wiktionary's lang_code pi stays
    # in the raw record).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Pali/ — "8,830 distinct words"; 10,706
    # records in the 2026-10-30 extraction (the per-language file, 36,758,237
    # B). Census through the house parser: 10,706 entries / 3,609 reflex rows
    # (1,870 etymon + 1,739 descendant) / 5 glossless / 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryPi < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-pi",
        name: "Wiktionary Pali — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Pali/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Pali.jsonl"
      LANG_CODE = "pi"
      DICTIONARY_SLUG = "wiktionary-pi"
      LANGUAGE = "pli"
      TITLE = "Wiktionary — Pali (kaikki.org extract)"
    end
  end
end
