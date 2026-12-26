# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Sundanese: English Wiktionary's Old Sundanese entries
    # from kaikki.org's wiktextract extraction (the lang_code "osn"
    # split), on the shared WiktionaryKaikki base — Old Sundanese words of
    # the palm-leaf manuscripts and charters, with Proto-Malayo-Polynesian
    # etymons and descendants into Sundanese.
    #
    # Stored language osn — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20Sundanese/ — no per-language page (404: below
    # kaikki's listing threshold); 191 records in the 2026-10-30 extraction (the
    # osn split of the held raw dump).
    # Dry parse through the house parser: 191 entries / 229 reflex rows
    # (132 etymon + 97 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryOsn < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-osn",
        name: "Wiktionary Old Sundanese — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Sundanese/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldSundanese.jsonl"
      LANG_CODE = "osn"
      DICTIONARY_SLUG = "wiktionary-osn"
      LANGUAGE = "osn"
      TITLE = "Wiktionary — Old Sundanese (kaikki.org extract)"
    end
  end
end
