# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Lydian: English Wiktionary's Lydian entries from
    # kaikki.org's wiktextract extraction (the lang_code "xld" split), on
    # the shared WiktionaryKaikki base — Lydian words of the inscriptions in the
    # Lydian alphabet, with Proto-Anatolian and Proto-Indo-European etymons.
    #
    # Stored language xld — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Lydian/ — no per-language page (below
    # kaikki's listing threshold);
    # 51 records in the 2026-10-30 extraction (the xld split of the
    # held raw dump).
    # Dry parse through the house parser: 51 entries / 21 reflex rows (13 etymon
    # + 8 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryXld < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xld",
        name: "Wiktionary Lydian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Lydian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Lydian.jsonl"
      LANG_CODE = "xld"
      DICTIONARY_SLUG = "wiktionary-xld"
      LANGUAGE = "xld"
      TITLE = "Wiktionary — Lydian (kaikki.org extract)"
    end
  end
end
