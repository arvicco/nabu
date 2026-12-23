# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Tundra Nenets: English Wiktionary's Tundra Nenets entries from
    # kaikki.org's wiktextract extraction (the lang_code "yrk-tun" split), on
    # the shared WiktionaryKaikki base — the library's first Nenets dictionary:
    # Tundra Nenets lemmas with Proto-Samoyedic etymons.
    #
    # Stored language yrk-tun — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Tundra%20Nenets/ — "459 distinct words"; 520
    # records in the 2026-10-30 extraction (the yrk-tun split of the held raw
    # dump). Dry parse through the house parser: 520 entries / 318 reflex rows
    # (313 etymon + 5 descendant), 0 glossless, 0 headwordless skips. Of the
    # records, 21 are form-of only (every sense an inflected-form pointer); the
    # family rule loads them as entries. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionaryYrkTun < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-yrk-tun",
        name: "Wiktionary Tundra Nenets — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Tundra%20Nenets/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-TundraNenets.jsonl"
      LANG_CODE = "yrk-tun"
      DICTIONARY_SLUG = "wiktionary-yrk-tun"
      LANGUAGE = "yrk-tun"
      TITLE = "Wiktionary — Tundra Nenets (kaikki.org extract)"
    end
  end
end
