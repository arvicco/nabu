# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Saka: English Wiktionary's Proto-Saka entries from kaikki.org's wiktextract
    # extraction (the lang_code "xsc-sak-pro" split), on the shared WiktionaryKaikki base — a
    # Proto-Saka reconstruction shelf: reconstructed headwords with descendant trees into Khotanese
    # and Tumshuqese, with the Saka loans into Tocharian.
    #
    # Stored language xsc-sak-pro — Wiktionary's code, verbatim; it reaches xsc-sak:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Saka/ — below kaikki's listing threshold (no shelf this
    # small has a per-language page; not requested); 8 records in the 2026-10-30 extraction (the
    # xsc-sak-pro split of the held raw dump). Dry parse through the house parser: 8 entries / 46
    # reflex rows (19 etymon + 27 descendant), 0 glossless, 0 headwordless skips. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionaryXscSakPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xsc-sak-pro",
        name: "Wiktionary Proto-Saka — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Saka/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSaka.jsonl"
      LANG_CODE = "xsc-sak-pro"
      DICTIONARY_SLUG = "wiktionary-xsc-sak-pro"
      LANGUAGE = "xsc-sak-pro"
      TITLE = "Wiktionary — Proto-Saka (kaikki.org extract)"
    end
  end
end
