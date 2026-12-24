# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Central Mansi: English Wiktionary's Central Mansi entries from
    # kaikki.org's wiktextract extraction (the lang_code "mns-cen" split), on the
    # shared WiktionaryKaikki base — the library's Central Mansi dictionary rows:
    # lemmas of the extinct Central (Konda) Mansi with Proto-Mansi and Proto-Uralic
    # etymons.
    #
    # Stored language mns-cen — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Central%20Mansi/ — no per-language page (below
    # kaikki's listing threshold); 278 records in the 2026-10-30 extraction (the
    # mns-cen split of the held raw dump). Dry parse through the house parser: 278
    # entries / 289 reflex rows (289 etymon + 0 descendant), 0 glossless, 0
    # headwordless skips. None of the records is form-of only. Route and license:
    # the WiktionaryKaikki class note.
    class WiktionaryMnsCen < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mns-cen",
        name: "Wiktionary Central Mansi — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Central%20Mansi/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-CentralMansi.jsonl"
      LANG_CODE = "mns-cen"
      DICTIONARY_SLUG = "wiktionary-mns-cen"
      LANGUAGE = "mns-cen"
      TITLE = "Wiktionary — Central Mansi (kaikki.org extract)"
    end
  end
end
