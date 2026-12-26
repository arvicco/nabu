# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-South Picene: English Wiktionary's South Picene entries
    # from kaikki.org's wiktextract extraction (the lang_code "spx"
    # split), on the shared WiktionaryKaikki base — South Picene words and
    # names of the inscriptions with Proto-Italic etymons.
    #
    # Stored language spx — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/South%20Picene/ — no per-language page (404: below
    # kaikki's listing threshold); 54 records in the 2026-10-30 extraction (the
    # spx split of the held raw dump).
    # Dry parse through the house parser: 54 entries / 41 reflex rows (41
    # etymon + 0 descendant), 0 glossless, 1 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionarySpx < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-spx",
        name: "Wiktionary South Picene — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/South%20Picene/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-SouthPicene.jsonl"
      LANG_CODE = "spx"
      DICTIONARY_SLUG = "wiktionary-spx"
      LANGUAGE = "spx"
      TITLE = "Wiktionary — South Picene (kaikki.org extract)"
    end
  end
end
