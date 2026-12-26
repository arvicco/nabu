# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Moabite: English Wiktionary's Moabite entries from
    # kaikki.org's wiktextract extraction (the lang_code "obm" split), on
    # the shared WiktionaryKaikki base — Moabite words of the Mesha stele
    # and the smaller inscriptions with Proto-Semitic etymons.
    #
    # Stored language obm — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Moabite/ — no per-language page (404: below
    # kaikki's listing threshold); 34 records in the 2026-10-30 extraction (the
    # obm split of the held raw dump).
    # Dry parse through the house parser: 34 entries / 22 reflex rows (15
    # etymon + 7 descendant), 0 glossless, 1 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryObm < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-obm",
        name: "Wiktionary Moabite — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Moabite/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Moabite.jsonl"
      LANG_CODE = "obm"
      DICTIONARY_SLUG = "wiktionary-obm"
      LANGUAGE = "obm"
      TITLE = "Wiktionary — Moabite (kaikki.org extract)"
    end
  end
end
