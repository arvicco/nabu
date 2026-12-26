# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Mixtec: English Wiktionary's Proto-Mixtec entries from
    # kaikki.org's wiktextract extraction (the lang_code "omq-mxt-pro" split), on
    # the shared WiktionaryKaikki base — a Proto-Mixtec reconstruction shelf:
    # reconstructed headwords with descendant trees into some thirty Mixtec
    # varieties (San Miguel el Grande, San Juan Colorado, Yosondúa, Magdalena
    # Peñasco).
    #
    # Stored language omq-mxt-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Proto-Mixtec/ — no per-language page (404: below
    # kaikki's listing threshold); 245 records in the 2026-10-30 extraction (the
    # omq-mxt-pro split of the held raw dump). Dry parse through the house parser:
    # 245 entries / 1623 reflex rows (1 etymon + 1622 descendant), 0 glossless, 0
    # headwordless skips. Route and license: the WiktionaryKaikki class note.
    class WiktionaryOmqMxtPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-omq-mxt-pro",
        name: "Wiktionary Proto-Mixtec — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Mixtec/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoMixtec.jsonl"
      LANG_CODE = "omq-mxt-pro"
      DICTIONARY_SLUG = "wiktionary-omq-mxt-pro"
      LANGUAGE = "omq-mxt-pro"
      TITLE = "Wiktionary — Proto-Mixtec (kaikki.org extract)"
    end
  end
end
