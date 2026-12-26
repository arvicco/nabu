# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Javanese: English Wiktionary's Old Javanese entries
    # from kaikki.org's wiktextract extraction (the lang_code "kaw"
    # split), on the shared WiktionaryKaikki base — Old Javanese words of
    # the kakawin and the charters with Sanskrit and
    # Proto-Malayo-Polynesian etymons and descendant trees into Javanese,
    # Indonesian, Balinese and Malay.
    #
    # Stored language kaw — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20Javanese/ — "1923 distinct words" (read 2026-12-26);
    # 2,348 records (1,923 distinct words) in the 2026-10-30 extraction (the
    # kaw split of the held raw dump).
    # Dry parse through the house parser: 2,348 entries / 5,026 reflex
    # rows (1,583 etymon + 3,443 descendant), 5 glossless (loaded), 5
    # form-of only (loaded under the family rule), 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryKaw < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-kaw",
        name: "Wiktionary Old Javanese — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Javanese/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldJavanese.jsonl"
      LANG_CODE = "kaw"
      DICTIONARY_SLUG = "wiktionary-kaw"
      LANGUAGE = "kaw"
      TITLE = "Wiktionary — Old Javanese (kaikki.org extract)"
    end
  end
end
