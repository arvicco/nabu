# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Indo-Aryan: English Wiktionary's Proto-Indo-Aryan entries from kaikki.org's
    # wiktextract extraction (the lang_code "inc-pro" split), on the shared WiktionaryKaikki base —
    # a Proto-Indo-Aryan reconstruction shelf: reconstructed headwords with descendant trees into
    # Vedic and Classical Sanskrit, the Prakrits and Pali and the modern Indo-Aryan languages, with
    # the Indo-Aryan words of the Mitanni treaties in Hittite.
    #
    # Stored language inc-pro — Wiktionary's code, verbatim; it reaches inc:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Indo-Aryan/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 5 records in the 2026-10-30 extraction
    # (the inc-pro split of the held raw dump). Dry parse through the house parser: 5 entries / 90
    # reflex rows (6 etymon + 84 descendant), 0 glossless, 0 headwordless skips. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionaryIncPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-inc-pro",
        name: "Wiktionary Proto-Indo-Aryan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Indo-Aryan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoIndoAryan.jsonl"
      LANG_CODE = "inc-pro"
      DICTIONARY_SLUG = "wiktionary-inc-pro"
      LANGUAGE = "inc-pro"
      TITLE = "Wiktionary — Proto-Indo-Aryan (kaikki.org extract)"
    end
  end
end
