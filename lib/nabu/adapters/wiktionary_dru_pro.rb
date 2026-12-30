# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Rukai: English Wiktionary's Proto-Rukai entries from kaikki.org's wiktextract
    # extraction (the lang_code "dru-pro" split), on the shared WiktionaryKaikki base — a
    # Proto-Rukai reconstruction shelf: reconstructed headwords with descendant trees into the Rukai
    # dialects of southern Taiwan.
    #
    # Stored language dru-pro — Wiktionary's code, verbatim; it reaches dru:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Rukai/ — below kaikki's listing threshold (no shelf this
    # small has a per-language page; not requested); 86 records in the 2026-10-30 extraction (the
    # dru-pro split of the held raw dump). Dry parse through the house parser: 86 entries / 98
    # reflex rows (0 etymon + 98 descendant), 0 glossless, 0 headwordless skips. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionaryDruPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-dru-pro",
        name: "Wiktionary Proto-Rukai — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Rukai/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoRukai.jsonl"
      LANG_CODE = "dru-pro"
      DICTIONARY_SLUG = "wiktionary-dru-pro"
      LANGUAGE = "dru-pro"
      TITLE = "Wiktionary — Proto-Rukai (kaikki.org extract)"
    end
  end
end
