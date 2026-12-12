# frozen_string_literal: true

require_relative "sefaria_lexicon"

module Nabu
  module Adapters
    # The Biblical Aramaic part of Brown, Driver & Briggs, *A Hebrew and
    # English Lexicon of the Old Testament* (Oxford, 1906) as Sefaria serves
    # it (lexicon "BDB Aramaic Dictionary", index "BDB Aramaic"): the
    # vocabulary of the Aramaic chapters of Daniel and Ezra (and the
    # Aramaic words of Gen 31:47, Jer 10:11).
    #
    # Beside hebrew-lexicon: the OSHB BDB outline carries its Aramaic
    # entries inside the one "bdb" shelf (852, annotated arc); this shelf is
    # Sefaria's full article text, slugged "bdb-aramaic", Sefaria's ids.
    #
    # == Counts (dry parse of the 2026-12-12 dump)
    #
    # 863 entries (Sefaria's lexicon collection holds 863 — no residue), 0
    # errored; 3,651 citation rows, 3,649 onto the held oshb text (Daniel
    # and Ezra above all); 1,300 crossrefs (into this shelf and into
    # bdb-full, whose Hebrew articles it points at).
    #
    # == Licence (Sefaria version record, read 2026-12-13)
    #
    # /api/texts/versions/BDB_Aramaic: the 1906 Oxford versionTitle,
    # license "Public Domain" → class open; credit Sefaria.
    class BdbAramaic < SefariaLexicon
      MANIFEST = Nabu::SourceManifest.new(
        id: "bdb-aramaic",
        name: "Brown–Driver–Briggs, the Biblical Aramaic lexicon (1906) — Sefaria",
        license: "Public Domain (Sefaria version record: \"A Hebrew and English lexicon of the Old Testament, " \
                 "by Francis Brown. With the co-operation of S. R. Driver and Charles A. Briggs. Oxford, 1906\", " \
                 "license \"Public Domain\"; digitized text served by Sefaria, sefaria.org)",
        license_class: "open",
        upstream_url: SefariaLexiconFetch::DUMP_URL,
        parser_family: "sefaria-lexicon"
      )

      LEXICON = "BDB Aramaic Dictionary"
      DICTIONARY_SLUG = "bdb-aramaic"
      TITLE = "A Hebrew and English Lexicon of the Old Testament (Brown–Driver–Briggs, 1906): " \
              "the Aramaic part — Biblical Aramaic–English"
      LANGUAGE = "arc"
    end
  end
end
