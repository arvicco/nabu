# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Messapic: English Wiktionary's Messapic entries from
    # kaikki.org's wiktextract extraction (the lang_code "cms" split), on
    # the shared WiktionaryKaikki base — Messapic words and names of the
    # inscriptions of Apulia with Proto-Indo-European etymons.
    #
    # Stored language cms — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Messapic/ — no per-language page (404: below
    # kaikki's listing threshold); 14 records in the 2026-10-30 extraction (the
    # cms split of the held raw dump).
    # Dry parse through the house parser: 14 entries / 9 reflex rows (9
    # etymon + 0 descendant), 0 glossless, 0 headwordless skips. Route and
    # license: the WiktionaryKaikki class note.
    class WiktionaryCms < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cms",
        name: "Wiktionary Messapic — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Messapic/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Messapic.jsonl"
      LANG_CODE = "cms"
      DICTIONARY_SLUG = "wiktionary-cms"
      LANGUAGE = "cms"
      TITLE = "Wiktionary — Messapic (kaikki.org extract)"
    end
  end
end
