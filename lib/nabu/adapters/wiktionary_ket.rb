# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ket: English Wiktionary's Ket entries from kaikki.org's
    # wiktextract extraction (the lang_code "ket" split), on the shared
    # WiktionaryKaikki base — the library's first Ket dictionary: the last
    # living Yeniseian language, with Proto-Yeniseian etymons.
    #
    # Stored language ket — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Ket/ — "743 distinct words"; 993 records in
    # the 2026-10-30 extraction (the ket split of the held raw dump). Dry parse
    # through the house parser: 993 entries / 974 reflex rows (974 etymon + 0
    # descendant), 0 glossless, 0 headwordless skips. Of the records, 15 are
    # form-of only (every sense an inflected-form pointer); the family rule
    # loads them as entries. Route and license: the WiktionaryKaikki class note.
    class WiktionaryKet < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ket",
        name: "Wiktionary Ket — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ket/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Ket.jsonl"
      LANG_CODE = "ket"
      DICTIONARY_SLUG = "wiktionary-ket"
      LANGUAGE = "ket"
      TITLE = "Wiktionary — Ket (kaikki.org extract)"
    end
  end
end
