# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Ancient Greek: English Wiktionary's Ancient Greek entries
    # from kaikki.org's wiktextract extraction (the lang_code "grc" split), on
    # the shared WiktionaryKaikki base — a second Ancient Greek dictionary
    # beside LSJ: Wiktionary's lemmas and forms with PIE and Proto-Hellenic
    # etymons and descendant trees into Modern Greek, Latin and the European
    # loan lanes.
    #
    # Stored language grc (639-3, the registry anchor).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Ancient%20Greek/ — "65,105 distinct
    # words"; 69,171 records in the 2026-10-30 extraction (the per-language
    # file, 409,139,720 B). Census through the house parser: 69,171 entries /
    # 62,706 reflex rows (5,737 etymon + 56,969 descendant) / 10 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryGrc < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-grc",
        name: "Wiktionary Ancient Greek — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Ancient%20Greek/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-AncientGreek.jsonl"
      LANG_CODE = "grc"
      DICTIONARY_SLUG = "wiktionary-grc"
      LANGUAGE = "grc"
      TITLE = "Wiktionary — Ancient Greek (kaikki.org extract)"
    end
  end
end
