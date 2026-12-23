# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Komi-Zyrian: English Wiktionary's Komi-Zyrian entries from
    # kaikki.org's wiktextract extraction (the lang_code "kpv" split), on the
    # shared WiktionaryKaikki base — the library's first Komi-Zyrian dictionary:
    # lemmas with Proto-Permic etymons.
    #
    # Stored language kpv — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Komi-Zyrian/ — "1,006 distinct words"; 1,162
    # records in the 2026-10-30 extraction (the kpv split of the held raw dump).
    # Dry parse through the house parser: 1,162 entries / 901 reflex rows (845
    # etymon + 56 descendant), 1 glossless, 0 headwordless skips. Of the
    # records, 51 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryKpv < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-kpv",
        name: "Wiktionary Komi-Zyrian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Komi-Zyrian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-KomiZyrian.jsonl"
      LANG_CODE = "kpv"
      DICTIONARY_SLUG = "wiktionary-kpv"
      LANGUAGE = "kpv"
      TITLE = "Wiktionary — Komi-Zyrian (kaikki.org extract)"
    end
  end
end
