# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Okinawan: English Wiktionary's Okinawan entries from
    # kaikki.org's wiktextract extraction (the lang_code "ryu" split), on the
    # shared WiktionaryKaikki base — the library's second Okinawan lexicon
    # beside the Okinawa-go Jiten: headwords in kanji and kana with their
    # Shuri readings, Proto-Ryukyuan and Japanese etymons, and the kanji
    # character records Wiktionary keeps for the language.
    #
    # Stored language ryu — Wiktionary's code, verbatim (the registry's
    # Okinawan anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Okinawan/ — "956 distinct words", 1,396
    # senses (the per-language page, read 2026-12-25; its JSONL is marked
    # "DEPRECATED, will be removed in the near future" — this shelf reads the
    # raw-dump split instead, the family route); 1,203 records in the
    # 2026-10-30 extraction (the ryu split of the held raw dump: words and
    # the kanji character records, one per part of speech). Dry parse
    # through the house parser: see the registry row for the entry count.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryRyu < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ryu",
        name: "Wiktionary Okinawan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Okinawan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Okinawan.jsonl"
      LANG_CODE = "ryu"
      DICTIONARY_SLUG = "wiktionary-ryu"
      LANGUAGE = "ryu"
      TITLE = "Wiktionary — Okinawan (kaikki.org extract)"
    end
  end
end
