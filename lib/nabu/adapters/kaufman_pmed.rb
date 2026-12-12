# frozen_string_literal: true

require_relative "lexibank_cldf"

module Nabu
  module Adapters
    # kaufman-pmed — Terrence Kaufman (with John Justeson), *A Preliminary
    # Mayan Etymological Dictionary* (2003; FAMSI report 01051), in the
    # lexibank CLDF edition (github.com/lexibank/kaufmanpmed, maintained by
    # Miguel Buitrago and Robert Forkel). The comparative lexicon of the
    # Mayan family: proto-Mayan and sub-group reconstructions (proto
    # Eastern/Western/Central Mayan, proto-Ch'olan, proto-Yukatekan,
    # proto-Greater K'iche'an …) heading cognate sets over the attested
    # languages from Wasteko to Mocho', with Classic Maya hieroglyphic
    # spellings (Epigraphic Mayan) and colonial Ch'olti' among the members.
    #
    # A declaration over the lexibank-cldf family (seam, folds, flags:
    # LexibankCldfParser). One dictionary shelf, one entry per cognate set,
    # the set's reconstruction (cognatesets.Form_ID, an Is_Proto variety)
    # as headword. Kaufman's semantic field (the dictionary's own chapter
    # order: KINSHIP & SOCIAL ORGANIZATION … GRAMMAR) rides each body.
    #
    # == Pin
    #
    # The repository has never tagged a release and is still being edited
    # upstream (commits 2026-11-02 … 2026-11-25; issue "Improve parser"
    # open), so following the default branch would land a different
    # dataset on every sync. The fetch is GitHub's commit-addressed archive
    # of the head observed at intake (the CommitArchive arm), sha256-pinned
    # (two downloads byte-identical at pin time). Moving to a later commit
    # is a deliberate re-pin: re-cut the fixture, re-read the README.
    #
    # == Grains (the archive's tree)
    #
    # cldf/ ACCEPTED (one document). raw/ REJECTED — pmed.txt, the
    # plaintext of the 2003 dictionary the lexibank script parses (its
    # source-reference tags and part-of-speech columns are not in the CLDF
    # yet), and sources.bib. etc/, lib/ and lexibank_kaufmanpmed.py are the
    # build machinery; README.md and CONTRIBUTORS.md the provenance.
    #
    # == Upstream count reconciliation (full dry parse at the pin)
    #
    # README: 129 varieties, 5,932 concepts, 40,424 lexemes, 37,812
    # cognates in 3,034 cognate sets. cognatesets.csv lists 3,078 sets:
    # 3,034 judged sets mint 3,034 entries (36,861 member reflex rows
    # beside the reconstruction heads); 44 listed sets carry a
    # reconstruction but no judged member and mint nothing (skipped by
    # rule, counted in the census) — 3,034 + 44 = 3,078.
    #
    # == Languages
    #
    # languages.csv carries no ISO 639-3 code, only Glottocodes (47 of
    # them). The dictionary language is `myn` (ISO 639-5 Mayan, the lect
    # registry's family anchor). The +varieties+ map sends the members the
    # registry holds onto their nodes: Epigraphic Mayan (EpM, and the two
    # epigraphic forms Kaufman tags with a Ch'olan or Yukatekan lean,
    # EpMCh / EpMYu) → emy; colonial Ch'olti' (CHT) → myn-chl; Q'eqchi'
    # and its five dialect rows (QEQ, QEQcah, QEQcha, QEQe, QEQlan, QEQw)
    # → kek. Every other attested member wears its Glottocode as lang_code
    # and stays display-only (the registry mints a modern Mayan language
    # only when a consumer holds its text); reconstructed varieties wear
    # the namespaced kaufman-pmed-<ID> (a proto never wears its family's
    # Glottocode). The proto-Mayan reconstructions (pM) only ever head a
    # set, and a set's headword takes the shelf language, so the 609
    # pM-headed sets sit on myn, not on its myn:pro stage
    # (config/postures/kaufman-pmed.yml).
    class KaufmanPmed < LexibankCldf
      DATASET = Dataset.new(
        slug: "kaufman-pmed",
        name: "A Preliminary Mayan Etymological Dictionary (Kaufman with Justeson 2003; " \
              "lexibank/kaufmanpmed CLDF)",
        title: "PMED — A Preliminary Mayan Etymological Dictionary (Kaufman with Justeson 2003)",
        label: "PMED",
        language: "myn",
        license: "CC BY 4.0 (README verbatim: \"This dataset is licensed under a CC-BY-4.0 license\"; " \
                 "cite Terrence Kaufman with John Justeson, A Preliminary Mayan Etymological Dictionary, " \
                 "2003, FAMSI report 01051, and the lexibank CLDF edition by Miguel Buitrago and " \
                 "Robert Forkel)",
        upstream_url: "https://github.com/lexibank/kaufmanpmed",
        release: LexibankCldf::CommitArchive.new(
          repo_url: "https://github.com/lexibank/kaufmanpmed",
          commit: "c29bbfb1bcd1f7d211cc72047e9dcb32e86db930", # main @ 2026-11-25
          sha256: "71c3808a6b90749dbc8efac50165bd4256f310293a69b51bfc6924d817918073"
        ),
        varieties: {
          "EpM" => "emy", "EpMCh" => "emy", "EpMYu" => "emy", "CHT" => "myn-chl",
          "QEQ" => "kek", "QEQcah" => "kek", "QEQcha" => "kek", "QEQe" => "kek",
          "QEQlan" => "kek", "QEQw" => "kek"
        },
        set_notes: { "Semantic_Field" => "semantic field", "Semantic_Subfield" => "semantic subfield" },
        rejected_grains: {
          "raw" => "upstream's plaintext of the 2003 dictionary (pmed.txt) and its bibliography"
        }
      )
    end
  end
end
