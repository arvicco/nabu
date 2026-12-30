# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Philippine: English Wiktionary's Proto-Philippine entries from kaikki.org's
    # wiktextract extraction (the lang_code "phi-pro" split), on the shared WiktionaryKaikki base —
    # a Proto-Philippine reconstruction shelf: reconstructed headwords with descendant trees into
    # the languages of the Philippines (Tagalog, Cebuano, Ilocano, Bikol, Hiligaynon, Kapampangan,
    # Waray and others).
    #
    # Stored language phi-pro — Wiktionary's code, verbatim; it reaches phi:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Philippine/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 100 records in the 2026-10-30 extraction
    # (the phi-pro split of the held raw dump). Dry parse through the house parser: 100 entries /
    # 1,482 reflex rows (17 etymon + 1,465 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryPhiPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-phi-pro",
        name: "Wiktionary Proto-Philippine — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Philippine/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoPhilippine.jsonl"
      LANG_CODE = "phi-pro"
      DICTIONARY_SLUG = "wiktionary-phi-pro"
      LANGUAGE = "phi-pro"
      TITLE = "Wiktionary — Proto-Philippine (kaikki.org extract)"
    end
  end
end
