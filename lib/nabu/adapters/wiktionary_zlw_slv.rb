# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Slovincian: English Wiktionary's Slovincian entries from
    # kaikki.org's wiktextract extraction (the lang_code "zlw-slv" split), on the
    # shared WiktionaryKaikki base — the library's first Slovincian dictionary: the
    # vocabulary of the extinct Pomeranian language recorded by Lorentz, with
    # Proto-Slavic etymons.
    #
    # Stored language zlw-slv — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Slovincian/ — "989 distinct words"; 1,041
    # records in the 2026-10-30 extraction (the zlw-slv split of the held raw dump).
    # Dry parse through the house parser: 1,041 entries / 14 reflex rows (13 etymon
    # + 1 descendant), 0 glossless, 0 headwordless skips. Of the records, 44 are
    # form-of only (every sense an inflected-form pointer); the family rule loads
    # them as entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryZlwSlv < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-zlw-slv",
        name: "Wiktionary Slovincian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Slovincian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Slovincian.jsonl"
      LANG_CODE = "zlw-slv"
      DICTIONARY_SLUG = "wiktionary-zlw-slv"
      LANGUAGE = "zlw-slv"
      TITLE = "Wiktionary — Slovincian (kaikki.org extract)"
    end
  end
end
