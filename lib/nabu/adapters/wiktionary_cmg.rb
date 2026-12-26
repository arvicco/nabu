# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Classical Mongolian: English Wiktionary's Classical
    # Mongolian entries from kaikki.org's wiktextract extraction (the
    # lang_code "cmg" split), on the shared WiktionaryKaikki base —
    # Classical (written) Mongolian words with Classical Tibetan and
    # Middle Mongol etymons and descendants into Mongolian and Buryat.
    #
    # Stored language cmg — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Classical%20Mongolian/ — no per-language page (404: below
    # kaikki's listing threshold); 57 records in the 2026-10-30 extraction (the
    # cmg split of the held raw dump).
    # Dry parse through the house parser: 57 entries / 149 reflex rows (38
    # etymon + 111 descendant), 2 glossless (loaded), 1 form-of only
    # (loaded under the family rule), 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryCmg < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cmg",
        name: "Wiktionary Classical Mongolian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Classical%20Mongolian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ClassicalMongolian.jsonl"
      LANG_CODE = "cmg"
      DICTIONARY_SLUG = "wiktionary-cmg"
      LANGUAGE = "cmg"
      TITLE = "Wiktionary — Classical Mongolian (kaikki.org extract)"
    end
  end
end
