# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Anatolian: English Wiktionary's Proto-Anatolian entries from kaikki.org's
    # wiktextract extraction (the lang_code "ine-ana-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Anatolian reconstruction shelf: reconstructed headwords with descendant trees
    # into Hittite, Palaic, Cuneiform and Hieroglyphic Luwian, Lycian, Lydian and Carian.
    #
    # Stored language ine-ana-pro — Wiktionary's code, verbatim; it reaches ine-ana:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Anatolian/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 31 records in the 2026-10-30 extraction
    # (the ine-ana-pro split of the held raw dump). Dry parse through the house parser: 31 entries /
    # 112 reflex rows (31 etymon + 81 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryIneAnaPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ine-ana-pro",
        name: "Wiktionary Proto-Anatolian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Anatolian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoAnatolian.jsonl"
      LANG_CODE = "ine-ana-pro"
      DICTIONARY_SLUG = "wiktionary-ine-ana-pro"
      LANGUAGE = "ine-ana-pro"
      TITLE = "Wiktionary — Proto-Anatolian (kaikki.org extract)"
    end
  end
end
