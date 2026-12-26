# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Polynesian: English Wiktionary's Proto-Polynesian entries from
    # kaikki.org's wiktextract extraction (the lang_code "poz-pol-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Polynesian reconstruction shelf:
    # reconstructed headwords with descendant trees into Tongic and Nuclear
    # Polynesian (Tongan, Māori, Hawaiian).
    #
    # Stored language poz-pol-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Polynesian/ — no per-language page (404: below
    # kaikki's listing threshold); 191 records in the 2026-10-30 extraction (the
    # poz-pol-pro split of the held raw dump). Dry parse through the house parser:
    # 191 entries / 2820 reflex rows (388 etymon + 2432 descendant), 1 glossless,
    # 0 headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryPozPolPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-pol-pro",
        name: "Wiktionary Proto-Polynesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Polynesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoPolynesian.jsonl"
      LANG_CODE = "poz-pol-pro"
      DICTIONARY_SLUG = "wiktionary-poz-pol-pro"
      LANGUAGE = "poz-pol-pro"
      TITLE = "Wiktionary — Proto-Polynesian (kaikki.org extract)"
    end
  end
end
