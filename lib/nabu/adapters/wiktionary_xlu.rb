# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Luwian: English Wiktionary's Luwian entries from kaikki.org's
    # wiktextract extraction (the lang_code "xlu" split), on the shared
    # WiktionaryKaikki base — the library's first Luwian dictionary rows: cuneiform
    # and hieroglyphic lemmas with Proto-Anatolian and Proto-Indo-European etymons.
    #
    # Stored language xlu — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Luwian/ — no per-language page (below kaikki's
    # listing threshold); 85 records in the 2026-10-30 extraction (the xlu split of
    # the held raw dump). Dry parse through the house parser: 85 entries / 92 reflex
    # rows (52 etymon + 40 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 3 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryXlu < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xlu",
        name: "Wiktionary Luwian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Luwian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Luwian.jsonl"
      LANG_CODE = "xlu"
      DICTIONARY_SLUG = "wiktionary-xlu"
      LANGUAGE = "xlu"
      TITLE = "Wiktionary — Luwian (kaikki.org extract)"
    end
  end
end
