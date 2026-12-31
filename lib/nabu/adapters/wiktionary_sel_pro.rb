# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Selkup: English Wiktionary's Proto-Selkup entries from kaikki.org's
    # wiktextract extraction (the lang_code "sel-pro" split), on the shared WiktionaryKaikki base —
    # a Proto-Selkup reconstruction shelf: reconstructed headwords with descendant trees into the
    # Selkup dialects (Northern, Narym, Tym, Ket, Upper Ob).
    #
    # Stored language sel-pro — Wiktionary's code, verbatim; it reaches sel:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Selkup/ — below kaikki's listing threshold (no shelf this
    # small has a per-language page; not requested); 20 records in the 2026-10-30 extraction (the
    # sel-pro split of the held raw dump). Dry parse through the house parser: 20 entries / 110
    # reflex rows (35 etymon + 75 descendant), 0 glossless, 0 headwordless skips. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionarySelPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sel-pro",
        name: "Wiktionary Proto-Selkup — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Selkup/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoSelkup.jsonl"
      LANG_CODE = "sel-pro"
      DICTIONARY_SLUG = "wiktionary-sel-pro"
      LANGUAGE = "sel-pro"
      TITLE = "Wiktionary — Proto-Selkup (kaikki.org extract)"
    end
  end
end
