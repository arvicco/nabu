# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Primitive Irish: English Wiktionary's Primitive Irish
    # entries from kaikki.org's wiktextract extraction (the lang_code
    # "pgl" split), on the shared WiktionaryKaikki base — the names and
    # words of the ogham stones with Proto-Celtic etymons and descendant
    # trees into Old, Middle and Modern Irish, Scottish Gaelic and Manx.
    #
    # Stored language pgl — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Primitive%20Irish/ — no per-language page (404: below
    # kaikki's listing threshold); 73 records in the 2026-10-30 extraction (the
    # pgl split of the held raw dump).
    # Dry parse through the house parser: 73 entries / 264 reflex rows (57
    # etymon + 207 descendant), 0 glossless, 0 headwordless skips. Route
    # and license: the WiktionaryKaikki class note.
    class WiktionaryPgl < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-pgl",
        name: "Wiktionary Primitive Irish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Primitive%20Irish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-PrimitiveIrish.jsonl"
      LANG_CODE = "pgl"
      DICTIONARY_SLUG = "wiktionary-pgl"
      LANGUAGE = "pgl"
      TITLE = "Wiktionary — Primitive Irish (kaikki.org extract)"
    end
  end
end
