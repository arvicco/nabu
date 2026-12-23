# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Proto-Permic: English Wiktionary's Proto-Permic entries from
    # kaikki.org's wiktextract extraction (the lang_code "urj-prm-pro" split),
    # on the shared WiktionaryKaikki base — a Proto-Permic reconstruction shelf:
    # reconstructed headwords with Proto-Uralic etymons and descendant trees
    # into Komi and Udmurt.
    #
    # Stored language urj-prm-pro — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Proto-Permic/ — "450 distinct words"; 488
    # records in the 2026-10-30 extraction (the urj-prm-pro split of the held
    # raw dump). Dry parse through the house parser: 488 entries / 2,190 reflex
    # rows (248 etymon + 1,942 descendant), 0 glossless, 0 headwordless skips.
    # Of the records, 4 are form-of only (every sense an inflected-form
    # pointer); the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryUrjPrmPro < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-urj-prm-pro",
        name: "Wiktionary Proto-Permic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Proto-Permic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-ProtoPermic.jsonl"
      LANG_CODE = "urj-prm-pro"
      DICTIONARY_SLUG = "wiktionary-urj-prm-pro"
      LANGUAGE = "urj-prm-pro"
      TITLE = "Wiktionary — Proto-Permic (kaikki.org extract)"
    end
  end
end
