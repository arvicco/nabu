# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Vietic: English Wiktionary's Proto-Vietic entries from
    # kaikki.org's wiktextract extraction (the lang_code "mkh-vie-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Vietic reconstruction shelf:
    # reconstructed headwords with descendant trees into Vietnamese–Muong and the
    # other Vietic languages (Tho, Arem, Chut, Maleng, Thavung).
    #
    # Stored language mkh-vie-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Vietic/ — no per-language page (404: below
    # kaikki's listing threshold); 149 records in the 2026-10-30 extraction (the
    # mkh-vie-pro split of the held raw dump). Dry parse through the house parser:
    # 149 entries / 811 reflex rows (45 etymon + 766 descendant), 1 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryMkhViePro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mkh-vie-pro",
        name: "Wiktionary Proto-Vietic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Vietic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoVietic.jsonl"
      LANG_CODE = "mkh-vie-pro"
      DICTIONARY_SLUG = "wiktionary-mkh-vie-pro"
      LANGUAGE = "mkh-vie-pro"
      TITLE = "Wiktionary — Proto-Vietic (kaikki.org extract)"
    end
  end
end
