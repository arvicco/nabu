# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old Khmer: English Wiktionary's Old Khmer entries from
    # kaikki.org's wiktextract extraction (the lang_code "okz" split), on the
    # shared WiktionaryKaikki base — the library's first Old Khmer dictionary
    # rows: lemmas of the inscriptions with Sanskrit and Pali loan etymons,
    # Proto-Austroasiatic and Proto-Mon-Khmer etymons, and descendant trees into
    # Khmer, Thai and Lao.
    #
    # Stored language okz — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Old%20Khmer/ — "385 distinct words"; 510
    # records in the 2026-10-30 extraction (the okz split of the held raw dump).
    # Dry parse through the house parser: 510 entries / 618 reflex rows (213
    # etymon + 405 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 250 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryOkz < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-okz",
        name: "Wiktionary Old Khmer — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Khmer/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldKhmer.jsonl"
      LANG_CODE = "okz"
      DICTIONARY_SLUG = "wiktionary-okz"
      LANGUAGE = "okz"
      TITLE = "Wiktionary — Old Khmer (kaikki.org extract)"
    end
  end
end
