# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Nuclear Polynesian: English Wiktionary's Proto-Nuclear Polynesian entries
    # from kaikki.org's wiktextract extraction (the lang_code "poz-pnp-pro" split), on the shared
    # WiktionaryKaikki base — a Proto-Nuclear Polynesian reconstruction shelf: reconstructed
    # headwords with descendant trees into the Samoic languages and Eastern Polynesian (Hawaiian,
    # Māori, Tahitian, Rapa Nui).
    #
    # Stored language poz-pnp-pro — Wiktionary's code, verbatim; it reaches poz-pnp:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Nuclear%20Polynesian/ — below kaikki's listing threshold
    # (no shelf this small has a per-language page; not requested); 7 records in the 2026-10-30
    # extraction (the poz-pnp-pro split of the held raw dump). Dry parse through the house parser: 7
    # entries / 67 reflex rows (14 etymon + 53 descendant), 0 glossless, 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionaryPozPnpPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-poz-pnp-pro",
        name: "Wiktionary Proto-Nuclear Polynesian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Nuclear%20Polynesian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoNuclearPolynesian.jsonl"
      LANG_CODE = "poz-pnp-pro"
      DICTIONARY_SLUG = "wiktionary-poz-pnp-pro"
      LANGUAGE = "poz-pnp-pro"
      TITLE = "Wiktionary — Proto-Nuclear Polynesian (kaikki.org extract)"
    end
  end
end
