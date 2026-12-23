# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Yeniseian: English Wiktionary's Proto-Yeniseian entries
    # from kaikki.org's wiktextract extraction (the lang_code "qfa-yen-pro"
    # split), on the shared WiktionaryKaikki base — a Proto-Yeniseian
    # reconstruction shelf: reconstructed headwords with descendant trees into
    # Ket, Yugh, Kott, Arin and Pumpokol.
    #
    # Stored language qfa-yen-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Yeniseian/ — no per-language page
    # (below kaikki's listing threshold); 184 records in the 2026-10-30
    # extraction (the qfa-yen-pro split of the held raw dump). Dry parse through
    # the house parser: 184 entries / 1,720 reflex rows (28 etymon + 1,692
    # descendant), 0 glossless, 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryQfaYenPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-qfa-yen-pro",
        name: "Wiktionary Proto-Yeniseian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Yeniseian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoYeniseian.jsonl"
      LANG_CODE = "qfa-yen-pro"
      DICTIONARY_SLUG = "wiktionary-qfa-yen-pro"
      LANGUAGE = "qfa-yen-pro"
      TITLE = "Wiktionary — Proto-Yeniseian (kaikki.org extract)"
    end
  end
end
