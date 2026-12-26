# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Austroasiatic: English Wiktionary's Proto-Austroasiatic entries from
    # kaikki.org's wiktextract extraction (the lang_code "aav-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Austroasiatic reconstruction shelf:
    # reconstructed headwords with descendant trees into the Austroasiatic
    # branches (Bahnaric, Vietic, Katuic, Khmeric, Palaungic, Khmuic).
    #
    # Stored language aav-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Austroasiatic/ — no per-language page (404: below
    # kaikki's listing threshold); 206 records in the 2026-10-30 extraction (the
    # aav-pro split of the held raw dump). Dry parse through the house parser:
    # 206 entries / 1292 reflex rows (0 etymon + 1292 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryAavPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-aav-pro",
        name: "Wiktionary Proto-Austroasiatic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Austroasiatic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoAustroasiatic.jsonl"
      LANG_CODE = "aav-pro"
      DICTIONARY_SLUG = "wiktionary-aav-pro"
      LANGUAGE = "aav-pro"
      TITLE = "Wiktionary — Proto-Austroasiatic (kaikki.org extract)"
    end
  end
end
