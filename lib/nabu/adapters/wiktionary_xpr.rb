# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Parthian: English Wiktionary's Parthian entries from kaikki.org's
    # wiktextract extraction (the lang_code "xpr" split), on the shared
    # WiktionaryKaikki base — the library's first Parthian dictionary rows: lemmas
    # of the Arsacid inscriptions and the Manichaean texts, with descendant trees
    # into Armenian and Middle Persian.
    #
    # Stored language xpr — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Parthian/ — no per-language page (below kaikki's
    # listing threshold); 59 records in the 2026-10-30 extraction (the xpr split of
    # the held raw dump). Dry parse through the house parser: 59 entries / 202
    # reflex rows (31 etymon + 171 descendant), 0 glossless, 0 headwordless skips.
    # None of the records is form-of only. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryXpr < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xpr",
        name: "Wiktionary Parthian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Parthian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Parthian.jsonl"
      LANG_CODE = "xpr"
      DICTIONARY_SLUG = "wiktionary-xpr"
      LANGUAGE = "xpr"
      TITLE = "Wiktionary — Parthian (kaikki.org extract)"
    end
  end
end
