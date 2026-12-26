# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Newar: English Wiktionary's Newar entries from
    # kaikki.org's wiktextract extraction (the lang_code "new" split), on
    # the shared WiktionaryKaikki base — modern Newar (Nepal Bhasa) words
    # with Sanskrit, Proto-Sino-Tibetan and Classical Newari etymons.
    #
    # Stored language new — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Newar/ — no per-language page (404: below
    # kaikki's listing threshold); 434 records in the 2026-10-30 extraction (the
    # new split of the held raw dump).
    # Dry parse through the house parser: 434 entries / 127 reflex rows
    # (127 etymon + 0 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryNew < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-new",
        name: "Wiktionary Newar — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Newar/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Newar.jsonl"
      LANG_CODE = "new"
      DICTIONARY_SLUG = "wiktionary-new"
      LANGUAGE = "new"
      TITLE = "Wiktionary — Newar (kaikki.org extract)"
    end
  end
end
