# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Mansi: English Wiktionary's Proto-Mansi entries from kaikki.org's wiktextract
    # extraction (the lang_code "mns-pro" split), on the shared WiktionaryKaikki base — a
    # Proto-Mansi reconstruction shelf: reconstructed headwords with descendant trees into Northern,
    # Eastern, Western and Southern Mansi.
    #
    # Stored language mns-pro — Wiktionary's code, verbatim; it reaches mns:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Mansi/ — below kaikki's listing threshold (no shelf this
    # small has a per-language page; not requested); 99 records in the 2026-10-30 extraction (the
    # mns-pro split of the held raw dump). Dry parse through the house parser: 99 entries / 711
    # reflex rows (92 etymon + 619 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryMnsPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mns-pro",
        name: "Wiktionary Proto-Mansi — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Mansi/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMansi.jsonl"
      LANG_CODE = "mns-pro"
      DICTIONARY_SLUG = "wiktionary-mns-pro"
      LANGUAGE = "mns-pro"
      TITLE = "Wiktionary — Proto-Mansi (kaikki.org extract)"
    end
  end
end
