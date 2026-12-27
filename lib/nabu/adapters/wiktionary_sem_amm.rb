# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ammonite: English Wiktionary's Ammonite entries from
    # kaikki.org's wiktextract extraction (the lang_code "sem-amm" split), on
    # the shared WiktionaryKaikki base — Ammonite words and names of the Iron Age
    # inscriptions and seals, with Proto-Semitic etymons.
    #
    # Stored language sem-amm — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Ammonite/ — no per-language page (below
    # kaikki's listing threshold);
    # 10 records in the 2026-10-30 extraction (the sem-amm split of the
    # held raw dump).
    # Dry parse through the house parser: 10 entries / 4 reflex rows (4 etymon +
    # 0 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionarySemAmm < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sem-amm",
        name: "Wiktionary Ammonite — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ammonite/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Ammonite.jsonl"
      LANG_CODE = "sem-amm"
      DICTIONARY_SLUG = "wiktionary-sem-amm"
      LANGUAGE = "sem-amm"
      TITLE = "Wiktionary — Ammonite (kaikki.org extract)"
    end
  end
end
