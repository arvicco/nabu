# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # Eliezer Ben-Yehuda, *A Complete Dictionary of Ancient and Modern
    # Hebrew* (מלון הלשון העברית הישנה והחדשה; Berlin and Jerusalem, 1908–1959,
    # sixteen volumes, the later ones completed after his death in 1922 by
    # Hemda Ben-Yehuda and N. H. Tur-Sinai) in Project Ben-Yehuda's digital
    # edition, as Sefaria serves it (lexicon "Ben Yehuda Dictionary"): the
    # Hebrew of every period — Bible, Mishnah and Talmud, the medieval
    # literature, the revival — each word defined in Hebrew and documented
    # with quotations from its sources, often with its French, German or
    # English equivalent.
    #
    # Not the ben-yehuda source: that is Project Ben-Yehuda's literature
    # dump (pre-modern layer only); this shelf is the dictionary alone.
    #
    # == Language
    #
    # The shelf is heb (identity — Hebrew of all periods, the dictionary's
    # own title; Sefaria's lexicon tag is the same bare "heb"). heb is not
    # NFC-exempt: the text is NFC (9,054 documents carry pointing NFC
    # reorders).
    #
    # == Entry shape
    #
    # No sense tree: content.definition is a list of HTML paragraphs (the
    # printed article), with the grammar label and the quotations inline;
    # a quotation's source is a plain-text abbreviation ("ישע' כד כב"), not a
    # Sefaria ref, so it stays in the text — no citation row. Footnotes
    # (12,591 documents) leave "[n]" in the line and follow the paragraph as
    # "[n] text". The only links are Ben Yehuda → Ben Yehuda crossrefs. The
    # printed page number (page_num) and Sefaria's prev/next headword chain
    # are not rendered.
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 22,248 entries (Sefaria's lexicon collection holds 22,248 "Ben Yehuda
    # Dictionary" documents — no residue; rid unique; the same figure
    # Project Ben-Yehuda's site prints beside its lexicon listing,
    # 2026-12-13), 0 errored; 0 citation rows; 25,426 crossrefs inside the
    # shelf — 8,619 fold to exactly one headword, 16,807 to more than one
    # (homographs: the target's numeral is dropped from the fold, so the loader's
    # unique-match rule leaves those unresolved; the label still renders).
    #
    # == Licence (read 2026-12-13)
    #
    # Sefaria's version record (/api/texts/versions/Ben_Yehuda_Dictionary)
    # leaves the license field EMPTY; its versionSource is
    # https://www.benyehuda.org/ and its versionNotes call the edition "the
    # public-domain edition of Project Ben-Yehuda" (Hebrew: "נחלת הכלל").
    # Project Ben-Yehuda's own page for the dictionary
    # (https://benyehuda.org/read/24412) marks it "נחלת הכלל" — public
    # domain. Taken at face value → class open; credit Sefaria and Project
    # Ben-Yehuda.
    class BenYehudaDictionary < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "ben-yehuda-dictionary",
        name: "Ben-Yehuda, A Complete Dictionary of Ancient and Modern Hebrew (1908–1959) — Project " \
              "Ben-Yehuda edition, Sefaria",
        license: "Public Domain (Project Ben-Yehuda marks the dictionary \"נחלת הכלל\" — public domain; " \
                 "Sefaria's version record names it \"the public-domain edition of Project Ben-Yehuda\"; " \
                 "credit Sefaria, sefaria.org, and Project Ben-Yehuda, benyehuda.org)",
        license_class: "open",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "Ben Yehuda Dictionary"
      DICTIONARY_SLUG = "ben-yehuda-dictionary"
      TITLE = "A Complete Dictionary of Ancient and Modern Hebrew (Ben-Yehuda, 1908–1959) — Hebrew explained " \
              "in Hebrew"
      LANGUAGE = "heb"
    end
  end
end
