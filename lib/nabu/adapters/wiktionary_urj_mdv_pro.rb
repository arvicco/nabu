# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Mordvinic: English Wiktionary's Proto-Mordvinic entries from kaikki.org's
    # wiktextract extraction (the lang_code "urj-mdv-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Mordvinic reconstruction shelf: reconstructed headwords with descendant trees
    # into Erzya and Moksha.
    #
    # Stored language urj-mdv-pro — Wiktionary's code, verbatim; it reaches urj-mdv:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Mordvinic/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 81 records in the 2026-10-30 extraction
    # (the urj-mdv-pro split of the held raw dump). Dry parse through the house parser: 81 entries /
    # 245 reflex rows (83 etymon + 162 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryUrjMdvPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-urj-mdv-pro",
        name: "Wiktionary Proto-Mordvinic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Mordvinic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMordvinic.jsonl"
      LANG_CODE = "urj-mdv-pro"
      DICTIONARY_SLUG = "wiktionary-urj-mdv-pro"
      LANGUAGE = "urj-mdv-pro"
      TITLE = "Wiktionary — Proto-Mordvinic (kaikki.org extract)"
    end
  end
end
