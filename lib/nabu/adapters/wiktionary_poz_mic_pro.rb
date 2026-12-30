# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Micronesian: English Wiktionary's Proto-Micronesian entries from kaikki.org's
    # wiktextract extraction (the lang_code "poz-mic-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Micronesian reconstruction shelf: reconstructed headwords with descendant trees
    # into the Chuukic languages, Pohnpeian, Mokilese, Kosraean, Marshallese and Gilbertese.
    #
    # Stored language poz-mic-pro — Wiktionary's code, verbatim; it reaches poz-mic:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Micronesian/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 97 records in the 2026-10-30 extraction
    # (the poz-mic-pro split of the held raw dump). Dry parse through the house parser: 97 entries /
    # 797 reflex rows (15 etymon + 782 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryPozMicPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-mic-pro",
        name: "Wiktionary Proto-Micronesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Micronesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMicronesian.jsonl"
      LANG_CODE = "poz-mic-pro"
      DICTIONARY_SLUG = "wiktionary-poz-mic-pro"
      LANGUAGE = "poz-mic-pro"
      TITLE = "Wiktionary — Proto-Micronesian (kaikki.org extract)"
    end
  end
end
