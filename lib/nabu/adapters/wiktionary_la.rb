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
    # == The form-of opt-in
    #
    # wiktextract writes every inflected form as its own record whose
    # senses carry form_of → the lemma, and the family mints those as
    # entries by default. Latin is the one shelf that opts out
    # (skip_form_of_only?): 838,821 of its 893,463 records are form-of
    # only, and an inflected Latin form is already answered by the lemma
    # layer (define's LiLa fallback and the Latin form→lemma table, with
    # Lewis & Short as the lemma dictionary). Those records are counted as
    # skipped by rule with one aggregated note, never minted; a record
    # mixing lemma and form-of senses (211) is kept whole. Dry parse of
    # the la split of the 2026-10-30 extraction (2026-12-13), under the
    # rule: 54,642 entries (0 headwordless skips), 838,821 skipped by rule,
    # 257,609 reflex rows (9,073 etymon + 248,536 descendant), 64
    # glossless. The Greek shelf, without the opt-in, keeps
    # minting its 45,782 form-of records of 69,171.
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

      # The family's form-of opt-in (class note above).
      def self.skip_form_of_only? = true
    end
  end
end
