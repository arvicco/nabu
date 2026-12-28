# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # Brown, Driver & Briggs, *A Hebrew and English Lexicon of the Old
    # Testament* (Oxford, 1906) — the FULL lexicon text as Sefaria serves it
    # (lexicon "BDB Dictionary", index "BDB"): every Hebrew article with its
    # stems, senses and verse references. The Biblical Aramaic part is its
    # own Sefaria lexicon and its own shelf (Adapters::BdbAramaic).
    #
    # == Beside the held OSHB lexicon (hebrew-lexicon)
    #
    # hebrew-lexicon already carries a shelf slugged "bdb": the Open
    # Scriptures BDB OUTLINE (BrownDriverBriggs.xml — 11,845 skeleton
    # entries, mean text ~77 characters, print-page anchors only). This
    # shelf is the full article text, a different digitization (Sefaria's,
    # from the NLI copy of the 1906 print) with different ids (Sefaria's
    # rid BDB00001…), so source and shelf are both slugged "bdb-full" —
    # two shelves, never the same entries twice. Each entry's Strong
    # numbers become crossrefs onto hebrew-lexicon's Strong's shelf (the same number space), so the two
    # meet at the OSHB lemma. Sefaria's "BDB Augmented Strong" lexicon
    # (8,674 entries) IS the openscriptures Strong's file hebrew-lexicon
    # holds — a rejected grain here (the module fixture pins a specimen).
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 11,015 entries (rid BDB00001–, all unique; Sefaria's own count via the
    # lexicon collection, 11,015 documents — no residue), 0 errored;
    # 135,979 citation rows, 135,866 of them Tanakh verse refs onto the held
    # oshb text; 17,152 crossrefs (BDB → BDB, BDB → Strong's). Three entry
    # bodies carry Masoretic pointing that is not NFC-stable: kept
    # byte-verbatim (hbo is NFC-exempt).
    #
    # == Licence (Sefaria version record, read 2026-12-13)
    #
    # /api/texts/versions/BDB: versionTitle "A Hebrew and English lexicon
    # of the Old Testament, by Francis Brown. With the co-operation of S. R.
    # Driver and Charles A. Briggs. Oxford, 1906", license "Public Domain",
    # versionSource the NLI record → class open; credit Sefaria.
    class BdbFull < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "bdb-full",
        name: "Brown–Driver–Briggs Hebrew and English Lexicon (1906), full text — Sefaria",
        license: "Public Domain (Sefaria version record: \"A Hebrew and English lexicon of the Old Testament, " \
                 "by Francis Brown. With the co-operation of S. R. Driver and Charles A. Briggs. Oxford, 1906\", " \
                 "license \"Public Domain\"; digitized text served by Sefaria, sefaria.org)",
        license_class: "open",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "BDB Dictionary"
      DICTIONARY_SLUG = "bdb-full"
      TITLE = "A Hebrew and English Lexicon of the Old Testament (Brown–Driver–Briggs, 1906) — Biblical Hebrew–English"
      LANGUAGE = "hbo"
      # A root entry's gloss is often its leading etymological note, cut
      # open at its first citation ("(perhaps at least formally justified
      # as stem of …"; 277 entries): mended from the body, or nil.
      PARSER_OPTIONS = { mend_cut_notes: true }.freeze
    end
  end
end
