# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Malayo-Sumbawan: English Wiktionary's Proto-Malayo-Sumbawan entries from
    # kaikki.org's wiktextract extraction (the lang_code "poz-msa-pro" split), on the shared
    # WiktionaryKaikki base — a Proto-Malayo-Sumbawan reconstruction shelf: reconstructed headwords
    # with descendant trees into Malayo-Chamic, Sundanese, Madurese and Bali-Sasak-Sumbawa.
    #
    # Stored language poz-msa-pro — Wiktionary's code, verbatim; it reaches poz-msa:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Malayo-Sumbawan/ — below kaikki's listing threshold (no
    # shelf this small has a per-language page; not requested); 19 records in the 2026-10-30
    # extraction (the poz-msa-pro split of the held raw dump). Dry parse through the house parser:
    # 19 entries / 210 reflex rows (0 etymon + 210 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryPozMsaPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-msa-pro",
        name: "Wiktionary Proto-Malayo-Sumbawan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Malayo-Sumbawan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMalayoSumbawan.jsonl"
      LANG_CODE = "poz-msa-pro"
      DICTIONARY_SLUG = "wiktionary-poz-msa-pro"
      LANGUAGE = "poz-msa-pro"
      TITLE = "Wiktionary — Proto-Malayo-Sumbawan (kaikki.org extract)"
    end
  end
end
