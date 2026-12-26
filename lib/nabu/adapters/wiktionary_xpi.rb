# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Pictish: English Wiktionary's Pictish entries from
    # kaikki.org's wiktextract extraction (the lang_code "xpi" split), on
    # the shared WiktionaryKaikki base — the Pictish words and names of
    # the ogham stones and the place-name record, with Proto-Celtic and
    # Proto-Brythonic etymons.
    #
    # Stored language xpi — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Pictish/ — no per-language page (404: below
    # kaikki's listing threshold); 38 records in the 2026-10-30 extraction (the
    # xpi split of the held raw dump).
    # Dry parse through the house parser: 38 entries / 39 reflex rows (22
    # etymon + 17 descendant), 0 glossless, 1 form-of only (loaded under
    # the family rule), 0 headwordless skips. Route and license: the
    # WiktionaryKaikki class note.
    class WiktionaryXpi < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-xpi",
        name: "Wiktionary Pictish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Pictish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Pictish.jsonl"
      LANG_CODE = "xpi"
      DICTIONARY_SLUG = "wiktionary-xpi"
      LANGUAGE = "xpi"
      TITLE = "Wiktionary — Pictish (kaikki.org extract)"
    end
  end
end
