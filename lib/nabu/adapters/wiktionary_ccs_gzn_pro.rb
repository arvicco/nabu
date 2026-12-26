# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Georgian-Zan: English Wiktionary's Proto-Georgian-Zan entries from
    # kaikki.org's wiktextract extraction (the lang_code "ccs-gzn-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Georgian-Zan reconstruction shelf:
    # reconstructed headwords with descendant trees into Zan (Mingrelian, Laz) and
    # Old and modern Georgian.
    #
    # Stored language ccs-gzn-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Georgian-Zan/ — no per-language page (404: below
    # kaikki's listing threshold); 212 records in the 2026-10-30 extraction (the
    # ccs-gzn-pro split of the held raw dump). Dry parse through the house parser:
    # 212 entries / 1955 reflex rows (11 etymon + 1944 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryCcsGznPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-ccs-gzn-pro",
        name: "Wiktionary Proto-Georgian-Zan — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Georgian-Zan/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoGeorgianZan.jsonl"
      LANG_CODE = "ccs-gzn-pro"
      DICTIONARY_SLUG = "wiktionary-ccs-gzn-pro"
      LANGUAGE = "ccs-gzn-pro"
      TITLE = "Wiktionary — Proto-Georgian-Zan (kaikki.org extract)"
    end
  end
end
