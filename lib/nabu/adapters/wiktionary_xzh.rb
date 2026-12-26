# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Zhang-Zhung: English Wiktionary's Zhang-Zhung entries from
    # kaikki.org's wiktextract extraction (the lang_code "xzh" split), on
    # the shared WiktionaryKaikki base — Zhang-Zhung words of the Bon glossaries
    # in Tibetan script.
    #
    # Stored language xzh — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Zhang-Zhung/ — no per-language page (below
    # kaikki's listing threshold);
    # 3 records in the 2026-10-30 extraction (the xzh split of the
    # held raw dump).
    # Dry parse through the house parser: 3 entries / 0 reflex rows (0 etymon + 0
    # descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryXzh < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xzh",
        name: "Wiktionary Zhang-Zhung — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Zhang-Zhung/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Zhang-Zhung.jsonl"
      LANG_CODE = "xzh"
      DICTIONARY_SLUG = "wiktionary-xzh"
      LANGUAGE = "xzh"
      TITLE = "Wiktionary — Zhang-Zhung (kaikki.org extract)"
    end
  end
end
