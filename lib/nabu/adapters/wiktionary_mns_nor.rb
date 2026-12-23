# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Northern Mansi: English Wiktionary's Northern Mansi entries
    # from kaikki.org's wiktextract extraction (the lang_code "mns-nor" split),
    # on the shared WiktionaryKaikki base — the library's first Mansi
    # dictionary: Northern Mansi lemmas with Proto-Mansi and Proto-Uralic
    # etymons.
    #
    # Stored language mns-nor — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Northern%20Mansi/ — "1,098 distinct words";
    # 1,153 records in the 2026-10-30 extraction (the mns-nor split of the held
    # raw dump). Dry parse through the house parser: 1,153 entries / 413 reflex
    # rows (400 etymon + 13 descendant), 1 glossless, 0 headwordless skips. Of
    # the records, 52 are form-of only (every sense an inflected-form pointer);
    # the family rule loads them as entries. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryMnsNor < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mns-nor",
        name: "Wiktionary Northern Mansi — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Northern%20Mansi/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-NorthernMansi.jsonl"
      LANG_CODE = "mns-nor"
      DICTIONARY_SLUG = "wiktionary-mns-nor"
      LANGUAGE = "mns-nor"
      TITLE = "Wiktionary — Northern Mansi (kaikki.org extract)"
    end
  end
end
