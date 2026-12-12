# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Finnic: English Wiktionary's Proto-Finnic entries from
    # kaikki.org's wiktextract extraction (the lang_code "urj-fin-pro" split),
    # on the shared WiktionaryKaikki base — the library's first Proto-Finnic
    # reconstruction shelf: reconstructed headwords with Proto-Uralic,
    # Proto-Finno-Permic and Germanic/Baltic loan etymons and descendant trees
    # into Finnish, Estonian, Võro, Votic, Ingrian, Karelian, Veps and
    # Livonian.
    #
    # Stored language urj-fin-pro — Wiktionary's code, verbatim (the
    # wiktionary-recon proto-shelf stance).
    #
    # == Upstream (census 2026-12-12)
    #
    # https://kaikki.org/dictionary/Proto-Finnic/ — "3,013 distinct words";
    # 3,188 records in the 2026-10-30 extraction (the per-language file,
    # 19,425,627 B). Census through the house parser: 3,188 entries / 30,477
    # reflex rows (1,696 etymon + 28,781 descendant) / 0 glossless / 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryUrjFinPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-urj-fin-pro",
        name: "Wiktionary Proto-Finnic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Finnic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoFinnic.jsonl"
      LANG_CODE = "urj-fin-pro"
      DICTIONARY_SLUG = "wiktionary-urj-fin-pro"
      LANGUAGE = "urj-fin-pro"
      TITLE = "Wiktionary — Proto-Finnic (kaikki.org extract)"
    end
  end
end
