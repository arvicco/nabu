# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Sogdian: English Wiktionary's Sogdian entries from kaikki.org's
    # wiktextract extraction (the lang_code "sog" split), on the shared
    # WiktionaryKaikki base — the library's first Sogdian dictionary rows: lemmas in
    # the Sogdian, Syriac and Manichaean scripts with Bactrian, Syriac and
    # Proto-Iranian etymons and descendant trees into Old Uyghur and the Turkic
    # languages.
    #
    # Stored language sog — Wiktionary's code, verbatim.
    #
    # == Upstream (census 2026-12-24)
    #
    # https://kaikki.org/dictionary/Sogdian/ — no per-language page (below kaikki's
    # listing threshold); 35 records in the 2026-10-30 extraction (the sog split of
    # the held raw dump). Dry parse through the house parser: 35 entries / 339
    # reflex rows (36 etymon + 303 descendant), 0 glossless, 0 headwordless skips.
    # None of the records is form-of only. Route and license: the WiktionaryKaikki
    # class note.
    class WiktionarySog < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sog",
        name: "Wiktionary Sogdian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Sogdian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Sogdian.jsonl"
      LANG_CODE = "sog"
      DICTIONARY_SLUG = "wiktionary-sog"
      LANGUAGE = "sog"
      TITLE = "Wiktionary — Sogdian (kaikki.org extract)"
    end
  end
end
