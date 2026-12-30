# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Yoruboid: English Wiktionary's Proto-Yoruboid entries from kaikki.org's
    # wiktextract extraction (the lang_code "alv-yrd-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Yoruboid reconstruction shelf: reconstructed headwords with descendant trees
    # into Yoruba, Itsekiri, Olukumi, Igala and the Ede dialects.
    #
    # Stored language alv-yrd-pro — Wiktionary's code, verbatim; it reaches alv-yrd:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Yoruboid/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 105 records in the 2026-10-30 extraction
    # (the alv-yrd-pro split of the held raw dump). Dry parse through the house parser: 105 entries
    # / 510 reflex rows (47 etymon + 463 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryAlvYrdPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-alv-yrd-pro",
        name: "Wiktionary Proto-Yoruboid — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Yoruboid/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoYoruboid.jsonl"
      LANG_CODE = "alv-yrd-pro"
      DICTIONARY_SLUG = "wiktionary-alv-yrd-pro"
      LANGUAGE = "alv-yrd-pro"
      TITLE = "Wiktionary — Proto-Yoruboid (kaikki.org extract)"
    end
  end
end
