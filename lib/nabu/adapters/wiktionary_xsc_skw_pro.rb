# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Saka-Wakhi: English Wiktionary's Proto-Saka-Wakhi entries from kaikki.org's
    # wiktextract extraction (the lang_code "xsc-skw-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Saka-Wakhi reconstruction shelf: reconstructed headwords with descendant trees
    # into Khotanese, Tumshuqese and Wakhi.
    #
    # Stored language xsc-skw-pro — Wiktionary's code, verbatim; it reaches xsc-skw:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Saka-Wakhi/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 5 records in the 2026-10-30 extraction
    # (the xsc-skw-pro split of the held raw dump). Dry parse through the house parser: 5 entries /
    # 26 reflex rows (9 etymon + 17 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryXscSkwPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xsc-skw-pro",
        name: "Wiktionary Proto-Saka-Wakhi — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Saka-Wakhi/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSakaWakhi.jsonl"
      LANG_CODE = "xsc-skw-pro"
      DICTIONARY_SLUG = "wiktionary-xsc-skw-pro"
      LANGUAGE = "xsc-skw-pro"
      TITLE = "Wiktionary — Proto-Saka-Wakhi (kaikki.org extract)"
    end
  end
end
