# frozen_string_literal: true

require_relative "wiktionary_kaikki"

module Nabu
  module Adapters
    # Wiktionary-Hungarian: English Wiktionary's Hungarian entries from
    # kaikki.org's wiktextract extraction (the lang_code "hu" split), on the
    # shared WiktionaryKaikki base — a Hungarian dictionary shelf, mostly the
    # modern lexicon, with Proto-Uralic etymons, the German, Latin, Greek and
    # French loan edges, and descendant trees into Rusyn, Romanian and the
    # Slavic neighbours.
    #
    # Stored language hun (Wiktionary's code is hu; the stored tag is the 639-3
    # code the codemap resolves).
    #
    # == The form-of opt-in
    #
    # Like the Latin shelf, Hungarian opts out of minting form-of-only records
    # (skip_form_of_only?): 37,136 of its 78,895 records are inflected-form
    # pointers (the plural, case and possessive forms of an agglutinative
    # language), which bury the lemmas in lookups and carry nothing a reader
    # of the lemma's entry lacks. They are counted as skipped by rule with one
    # aggregated note, never minted; a record mixing lemma and form-of senses
    # is kept whole. Dry parse of the hu split under the rule (2026-12-24):
    # 41,759 entries, 37,136 skipped by rule, 8,697 reflex rows (7,738 etymon
    # + 959 descendant), 1 glossless.
    #
    # == Upstream (census 2026-12-23)
    #
    # https://kaikki.org/dictionary/Hungarian/ — "72,929 distinct words"; 78,895
    # records in the 2026-10-30 extraction (the hu split of the held raw dump).
    # Dry parse through the house parser: 78,895 entries / 8,817 reflex rows
    # (7,741 etymon + 1,076 descendant), 1 glossless, 0 headwordless skips
    # without the opt-in. Route and license: the WiktionaryKaikki class note.
    class WiktionaryHu < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-hu",
        name: "Wiktionary Hungarian — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Hungarian/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Hungarian.jsonl"
      LANG_CODE = "hu"
      DICTIONARY_SLUG = "wiktionary-hu"
      LANGUAGE = "hun"
      TITLE = "Wiktionary — Hungarian (kaikki.org extract)"

      # The family's form-of opt-in (class note above).
      def self.skip_form_of_only? = true
    end
  end
end
