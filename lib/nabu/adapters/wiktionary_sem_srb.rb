# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Old South Arabian: English Wiktionary's Old South Arabian
    # entries from
    # kaikki.org's wiktextract extraction (the lang_code "sem-srb" split), on
    # the shared WiktionaryKaikki base — words of the South Arabian inscriptions
    # in the musnad script under Wiktionary's single Old South Arabian code, with
    # Proto-Semitic etymons.
    #
    # Stored language sem-srb — Wiktionary's code, verbatim (the codemap row
    # sem-srb → sem-osa places it on the Old South Arabian family node).
    #
    # == Upstream (census 2026-12-26)
    #
    # https://kaikki.org/dictionary/Old%20South%20Arabian/ — no per-language page
    # (below kaikki's listing threshold);
    # 127 records in the 2026-10-30 extraction (the sem-srb split of the
    # held raw dump).
    # Dry parse through the house parser: 127 entries / 41 reflex rows (39 etymon
    # + 2 descendant), 0 glossless, 0 headwordless skips.
    # Route and license: the WiktionaryKaikki class note.
    class WiktionarySemSrb < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-sem-srb",
        name: "Wiktionary Old South Arabian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20South%20Arabian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldSouthArabian.jsonl"
      LANG_CODE = "sem-srb"
      DICTIONARY_SLUG = "wiktionary-sem-srb"
      LANGUAGE = "sem-srb"
      TITLE = "Wiktionary — Old South Arabian (kaikki.org extract)"
    end
  end
end
