# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Nguni: English Wiktionary's Proto-Nguni entries from kaikki.org's wiktextract
    # extraction (the lang_code "bnt-ngu-pro" split), on the shared WiktionaryKaikki base — a
    # Proto-Nguni reconstruction shelf: reconstructed headwords with descendant trees into Zulu,
    # Xhosa, Swazi, Northern and Southern Ndebele and Phuthi.
    #
    # Stored language bnt-ngu-pro — Wiktionary's code, verbatim; it reaches bnt-ngu:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Nguni/ — below kaikki's listing threshold (no shelf this
    # small has a per-language page; not requested); 114 records in the 2026-10-30 extraction (the
    # bnt-ngu-pro split of the held raw dump). Dry parse through the house parser: 114 entries / 606
    # reflex rows (74 etymon + 532 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryBntNguPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-bnt-ngu-pro",
        name: "Wiktionary Proto-Nguni — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Nguni/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoNguni.jsonl"
      LANG_CODE = "bnt-ngu-pro"
      DICTIONARY_SLUG = "wiktionary-bnt-ngu-pro"
      LANGUAGE = "bnt-ngu-pro"
      TITLE = "Wiktionary — Proto-Nguni (kaikki.org extract)"
    end
  end
end
