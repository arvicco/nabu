# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Norse: English Wiktionary's Proto-Norse entries from
    # kaikki.org's wiktextract extraction (the lang_code "gmq-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Norse reconstruction shelf:
    # reconstructed headwords with descendant trees into Old Norse and its West
    # and East branches (Old West Norse, Old East Norse, Old Gutnish), beside the
    # runic forms Wiktionary cites.
    #
    # Stored language gmq-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Norse/ — no per-language page (404: below
    # kaikki's listing threshold); 397 records in the 2026-10-30 extraction (the
    # gmq-pro split of the held raw dump). Dry parse through the house parser:
    # 397 entries / 4074 reflex rows (238 etymon + 3836 descendant), 0 glossless,
    # 0 headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryGmqPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-gmq-pro",
        name: "Wiktionary Proto-Norse — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Norse/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoNorse.jsonl"
      LANG_CODE = "gmq-pro"
      DICTIONARY_SLUG = "wiktionary-gmq-pro"
      LANGUAGE = "gmq-pro"
      TITLE = "Wiktionary — Proto-Norse (kaikki.org extract)"
    end
  end
end
