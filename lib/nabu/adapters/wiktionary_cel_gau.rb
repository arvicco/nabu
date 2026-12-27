# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Gaulish: English Wiktionary's Gaulish entries from
    # kaikki.org's wiktextract extraction (the lang_code "cel-gau" split), on
    # the shared WiktionaryKaikki base — Gaulish words of the inscriptions and of
    # the ancient glosses and names, with Proto-Celtic etymons.
    #
    # Stored language cel-gau — Wiktionary's code, verbatim (the registry anchor).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Gaulish/ — no per-language page (below
    # kaikki's listing threshold);
    # 184 records in the 2026-10-30 extraction (the cel-gau split of the
    # held raw dump).
    # Dry parse through the house parser: 184 entries / 668 reflex rows (196
    # etymon + 472 descendant), 1 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionaryCelGau < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cel-gau",
        name: "Wiktionary Gaulish — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Gaulish/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Gaulish.jsonl"
      LANG_CODE = "cel-gau"
      DICTIONARY_SLUG = "wiktionary-cel-gau"
      LANGUAGE = "cel-gau"
      TITLE = "Wiktionary — Gaulish (kaikki.org extract)"
    end
  end
end
