# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Tangut: English Wiktionary's Tangut entries from
    # kaikki.org's wiktextract extraction (the lang_code "txg" split), on
    # the shared WiktionaryKaikki base — Tangut characters with their
    # radical, stroke count and composition (1,796 of the 1,890 records;
    # 1,377 of them carry no gloss) and the words Wiktionary glosses in
    # English.
    #
    # Stored language txg — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Tangut/ — "1888 distinct words" (read 2026-12-26);
    # 1,890 records (1,888 distinct words) in the 2026-10-30 extraction (the
    # txg split of the held raw dump).
    # Dry parse through the house parser: 1,890 entries / 44 reflex rows
    # (44 etymon + 0 descendant), 1,377 glossless (loaded), 0 headwordless
    # skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryTxg < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-txg",
        name: "Wiktionary Tangut — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Tangut/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Tangut.jsonl"
      LANG_CODE = "txg"
      DICTIONARY_SLUG = "wiktionary-txg"
      LANGUAGE = "txg"
      TITLE = "Wiktionary — Tangut (kaikki.org extract)"
    end
  end
end
