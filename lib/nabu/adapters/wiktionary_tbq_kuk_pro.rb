# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Kuki-Chin: English Wiktionary's Proto-Kuki-Chin entries from kaikki.org's
    # wiktextract extraction (the lang_code "tbq-kuk-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Kuki-Chin reconstruction shelf: reconstructed headwords with descendant trees
    # into Mizo, Lai, Falam, Khumi, Mara and the other Kuki-Chin languages.
    #
    # Stored language tbq-kuk-pro — Wiktionary's code, verbatim; it reaches tbq-kuk:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Kuki-Chin/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 9 records in the 2026-10-30 extraction
    # (the tbq-kuk-pro split of the held raw dump). Dry parse through the house parser: 9 entries /
    # 45 reflex rows (7 etymon + 38 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryTbqKukPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-tbq-kuk-pro",
        name: "Wiktionary Proto-Kuki-Chin — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Kuki-Chin/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoKukiChin.jsonl"
      LANG_CODE = "tbq-kuk-pro"
      DICTIONARY_SLUG = "wiktionary-tbq-kuk-pro"
      LANGUAGE = "tbq-kuk-pro"
      TITLE = "Wiktionary — Proto-Kuki-Chin (kaikki.org extract)"
    end
  end
end
