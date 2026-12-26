# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Classical Quechua: English Wiktionary's Classical Quechua
    # entries from kaikki.org's wiktextract extraction (the lang_code
    # "qwc" split), on the shared WiktionaryKaikki base — ten nouns of the
    # colonial lingua franca of the Andes (llama among them) with the
    # loans they gave Spanish and English.
    #
    # Stored language qwc — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Classical%20Quechua/ — no per-language page (404: below
    # kaikki's listing threshold); 10 records in the 2026-10-30 extraction (the
    # qwc split of the held raw dump).
    # Dry parse through the house parser: 10 entries / 8 reflex rows (1
    # etymon + 7 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryQwc < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-qwc",
        name: "Wiktionary Classical Quechua — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Classical%20Quechua/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ClassicalQuechua.jsonl"
      LANG_CODE = "qwc"
      DICTIONARY_SLUG = "wiktionary-qwc"
      LANGUAGE = "qwc"
      TITLE = "Wiktionary — Classical Quechua (kaikki.org extract)"
    end
  end
end
