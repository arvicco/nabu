# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Eastern Malayo-Polynesian: English Wiktionary's Proto-Eastern
    # Malayo-Polynesian entries from kaikki.org's wiktextract extraction (the lang_code "pqe-pro"
    # split), on the shared WiktionaryKaikki base — a Proto-Eastern Malayo-Polynesian reconstruction
    # shelf: reconstructed headwords with descendant trees into South Halmahera–West New Guinea and
    # Oceanic (Fijian, Rotuman, Micronesian, Polynesian).
    #
    # Stored language pqe-pro — Wiktionary's code, verbatim; it reaches pqe:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Eastern%20Malayo-Polynesian/ — below kaikki's listing
    # threshold (no shelf this small has a per-language page; not requested); 19 records in the
    # 2026-10-30 extraction (the pqe-pro split of the held raw dump). Dry parse through the house
    # parser: 19 entries / 211 reflex rows (0 etymon + 211 descendant), 0 glossless, 0 headwordless
    # skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryPqePro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-pqe-pro",
        name: "Wiktionary Proto-Eastern Malayo-Polynesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Eastern%20Malayo-Polynesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoEasternMalayoPolynesian.jsonl"
      LANG_CODE = "pqe-pro"
      DICTIONARY_SLUG = "wiktionary-pqe-pro"
      LANGUAGE = "pqe-pro"
      TITLE = "Wiktionary — Proto-Eastern Malayo-Polynesian (kaikki.org extract)"
    end
  end
end
