# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Bahnaric: English Wiktionary's Proto-Bahnaric entries from kaikki.org's
    # wiktextract extraction (the lang_code "mkh-ban-pro" split), on the shared WiktionaryKaikki
    # base — a Proto-Bahnaric reconstruction shelf: reconstructed headwords with descendant trees
    # into Bahnar and the other Bahnaric languages.
    #
    # Stored language mkh-ban-pro — Wiktionary's code, verbatim; it reaches mkh-ban:pro through the
    # registry's universal codemap row.
    #
    # == Upstream (census 2026-12-30)
    #
    # https://kaikki.org/dictionary/Proto-Bahnaric/ — below kaikki's listing threshold (no shelf
    # this small has a per-language page; not requested); 26 records in the 2026-10-30 extraction
    # (the mkh-ban-pro split of the held raw dump). Dry parse through the house parser: 26 entries /
    # 50 reflex rows (25 etymon + 25 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryMkhBanPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mkh-ban-pro",
        name: "Wiktionary Proto-Bahnaric — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Bahnaric/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoBahnaric.jsonl"
      LANG_CODE = "mkh-ban-pro"
      DICTIONARY_SLUG = "wiktionary-mkh-ban-pro"
      LANGUAGE = "mkh-ban-pro"
      TITLE = "Wiktionary — Proto-Bahnaric (kaikki.org extract)"
    end
  end
end
