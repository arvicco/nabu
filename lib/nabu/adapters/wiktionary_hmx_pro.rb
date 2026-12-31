# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Hmong-Mien: English Wiktionary's Proto-Hmong-Mien entries from kaikki.org's
    # wiktextract extraction (the lang_code "hmx-pro" split), on the shared WiktionaryKaikki base —
    # a Proto-Hmong-Mien reconstruction shelf: reconstructed headwords with descendant trees into
    # Hmongic (White Hmong, Xiangxi Miao) and Mienic (Iu Mien).
    #
    # Stored language hmx-pro — Wiktionary's code, verbatim; it reaches hmx:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Hmong-Mien/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 85 records in the 2026-10-30 extraction
    # (the hmx-pro split of the held raw dump). Dry parse through the house parser: 85 entries / 33
    # reflex rows (10 etymon + 23 descendant), 0 glossless, 0 headwordless skips. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionaryHmxPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-hmx-pro",
        name: "Wiktionary Proto-Hmong-Mien — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Hmong-Mien/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoHmongMien.jsonl"
      LANG_CODE = "hmx-pro"
      DICTIONARY_SLUG = "wiktionary-hmx-pro"
      LANGUAGE = "hmx-pro"
      TITLE = "Wiktionary — Proto-Hmong-Mien (kaikki.org extract)"
    end
  end
end
