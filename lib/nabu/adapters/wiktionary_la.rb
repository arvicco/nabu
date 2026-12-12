# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Latin: English Wiktionary's Latin entries from kaikki.org's
    # wiktextract extraction (the lang_code "la" split), on the shared
    # WiktionaryKaikki base — a Latin shelf beside Lewis & Short: lemmas
    # with PIE and Proto-Italic etymons and descendant trees into the
    # Romance languages and the European loan lanes.
    #
    # Stored language lat (639-3, the registry anchor; Wiktionary's "la" is
    # the parser's LANG_CODE_MAP la → lat).
    #
    # == The family rule, applied to Latin
    #
    # The family keeps EVERY record of the split as an entry, form-of
    # records included (wiktextract writes an inflected form as its own
    # record whose senses carry form_of → the lemma). Latin is where that
    # rule weighs: most of the split is inflected forms. Dry parse of the
    # la split of the 2026-10-30 extraction (2026-12-13): 893,463 records
    # → 893,463 entries (0 headwordless skips), 266,226 reflex rows (9,354
    # etymon + 256,872 descendant), 5,514 glossless. Of the records,
    # 838,821 are form-of only (every sense a form_of pointer) and 54,642
    # carry a lemma sense (211 of them mix lemma and form-of senses). The
    # Greek shelf loads its 45,782 form-of records of 69,171 under the
    # same rule.
    #
    # == Upstream (census 2026-12-13)
    #
    # https://kaikki.org/dictionary/Latin/ — "All word forms (843306
    # distinct words)": a count of distinct WORD strings, where the split
    # counts records (one per word × part of speech × etymology section,
    # so amicus adj + amicus noun are two) — the 50,157 residue is
    # homograph records. Route and license: the WiktionaryKaikki class
    # note.
    class WiktionaryLa < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-la",
        name: "Wiktionary Latin — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Latin/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Latin.jsonl"
      LANG_CODE = "la"
      DICTIONARY_SLUG = "wiktionary-la"
      LANGUAGE = "lat"
      TITLE = "Wiktionary — Latin (kaikki.org extract)"
    end
  end
end
