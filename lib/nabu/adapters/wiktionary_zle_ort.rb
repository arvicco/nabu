# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Ruthenian: English Wiktionary's Old Ruthenian entries
    # from kaikki.org's wiktextract extraction (the lang_code "zle-ort"
    # split), on the shared WiktionaryKaikki base — the library's first Old
    # Ruthenian (Ruthenian, prosta mova) dictionary: the chancery and literary
    # language of the Grand Duchy of Lithuania, with Old East Slavic etymons
    # and descendant trees into Ukrainian, Belarusian and Rusyn.
    #
    # Stored language zle-ort — Wiktionary's own code, verbatim (no ISO code).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Old%20Ruthenian/ — "692 distinct words";
    # 707 records in the 2026-10-30 extraction (the per-language file,
    # 2,633,834 B). Census through the house parser: 707 entries / 2,814
    # reflex rows (869 etymon + 1,945 descendant) / 5 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryZleOrt < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-zle-ort",
        name: "Wiktionary Old Ruthenian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Ruthenian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldRuthenian.jsonl"
      LANG_CODE = "zle-ort"
      DICTIONARY_SLUG = "wiktionary-zle-ort"
      LANGUAGE = "zle-ort"
      TITLE = "Wiktionary — Old Ruthenian (kaikki.org extract)"
    end
  end
end
