# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Tai: English Wiktionary's Proto-Tai entries from
    # kaikki.org's wiktextract extraction (the lang_code "tai-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Tai reconstruction shelf:
    # reconstructed headwords with descendant trees into Northern, Central and
    # Southwestern Tai (Thai, Lao, Zhuang, Tày).
    #
    # Stored language tai-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Tai/ — no per-language page (404: below
    # kaikki's listing threshold); 163 records in the 2026-10-30 extraction (the
    # tai-pro split of the held raw dump). Dry parse through the house parser:
    # 163 entries / 1535 reflex rows (15 etymon + 1520 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryTaiPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-tai-pro",
        name: "Wiktionary Proto-Tai — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Tai/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoTai.jsonl"
      LANG_CODE = "tai-pro"
      DICTIONARY_SLUG = "wiktionary-tai-pro"
      LANGUAGE = "tai-pro"
      TITLE = "Wiktionary — Proto-Tai (kaikki.org extract)"
    end
  end
end
