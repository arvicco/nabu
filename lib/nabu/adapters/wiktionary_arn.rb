# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Mapudungun: English Wiktionary's Mapudungun entries from
    # kaikki.org's wiktextract extraction (the lang_code "arn" split), on the
    # shared WiktionaryKaikki base — the library's first Mapudungun dictionary:
    # a modern lexicon of the isolate of Chile and Argentina, with the Spanish
    # loan edges.
    #
    # Stored language arn — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Mapudungun/ — "876 distinct words"; 912
    # records in the 2026-10-30 extraction (the arn split of the held raw dump).
    # Dry parse through the house parser: 912 entries / 28 reflex rows (6 etymon
    # + 22 descendant), 0 glossless, 0 headwordless skips. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionaryArn < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-arn",
        name: "Wiktionary Mapudungun — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Mapudungun/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Mapudungun.jsonl"
      LANG_CODE = "arn"
      DICTIONARY_SLUG = "wiktionary-arn"
      LANGUAGE = "arn"
      TITLE = "Wiktionary — Mapudungun (kaikki.org extract)"
    end
  end
end
