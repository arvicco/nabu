# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Nuristani: English Wiktionary's Proto-Nuristani entries from kaikki.org's
    # wiktextract extraction (the lang_code "iir-nur-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Nuristani reconstruction shelf: reconstructed headwords with descendant trees
    # into the Nuristani languages (Kamkata-viri, Ashkun, Waigali, Prasun) and their dialects.
    #
    # Stored language iir-nur-pro — Wiktionary's code, verbatim; it reaches iir-nur:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Nuristani/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 67 records in the 2026-10-30 extraction
    # (the iir-nur-pro split of the held raw dump). Dry parse through the house parser: 67 entries /
    # 754 reflex rows (60 etymon + 694 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryIirNurPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-iir-nur-pro",
        name: "Wiktionary Proto-Nuristani — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Nuristani/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoNuristani.jsonl"
      LANG_CODE = "iir-nur-pro"
      DICTIONARY_SLUG = "wiktionary-iir-nur-pro"
      LANGUAGE = "iir-nur-pro"
      TITLE = "Wiktionary — Proto-Nuristani (kaikki.org extract)"
    end
  end
end
