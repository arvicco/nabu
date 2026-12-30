# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Malayo-Chamic: English Wiktionary's Proto-Malayo-Chamic entries from
    # kaikki.org's wiktextract extraction (the lang_code "poz-mcm-pro" split), on the shared
    # WiktionaryKaikki base — a Proto-Malayo-Chamic reconstruction shelf: reconstructed headwords
    # with descendant trees into Malayic (Malay, Indonesian, Iban, Minangkabau, Banjarese) and
    # Chamic.
    #
    # Stored language poz-mcm-pro — Wiktionary's code, verbatim; it reaches poz-mcm:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Malayo-Chamic/ — below kaikki's listing threshold (no
    # shelf this small has a per-language page; not requested); 18 records in the 2026-10-30
    # extraction (the poz-mcm-pro split of the held raw dump). Dry parse through the house parser:
    # 18 entries / 124 reflex rows (1 etymon + 123 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryPozMcmPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-mcm-pro",
        name: "Wiktionary Proto-Malayo-Chamic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Malayo-Chamic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMalayoChamic.jsonl"
      LANG_CODE = "poz-mcm-pro"
      DICTIONARY_SLUG = "wiktionary-poz-mcm-pro"
      LANGUAGE = "poz-mcm-pro"
      TITLE = "Wiktionary — Proto-Malayo-Chamic (kaikki.org extract)"
    end
  end
end
