# frozen_string_literal: true

require_relative "cdsl_dictionary"

module Nabu
  module Adapters
    # Otto Böhtlingk and Rudolph Roth, *Sanskrit-Wörterbuch* (St.
    # Petersburg: Kaiserliche Akademie der Wissenschaften, 1855–1875, 7
    # vols.) — the great Petersburg dictionary — in the Cologne CDSL
    # digitization (code PWG). Sanskrit headwords, German glosses.
    #
    # == Upstream (read 2026-12-12)
    #
    # pwgxml.zip (17,060,707 bytes, Last-Modified 2026-10-13): xml/pwg.xml
    # (65.1 MB, 123,366 H1 records), pwg.dtd, pwgheader.xml,
    # pwg-meta2.txt. One record = one entry.
    #
    # == Markup (what differs from MW)
    #
    # <s> SLP1 Sanskrit (619,696), <is> Sanskrit already in IAST (names,
    # gaṇa labels — passed through as printed), <ls> citations (801,794;
    # 233,059 carry an @n restoring an elided siglum, as in MW),
    # <div n="…"> sense divisions, <lex> grammar labels, <F> footnotes,
    # <gk>/<arab>/<rus>/<heb>/<mong> foreign-script comparanda (kept as
    # body text — the cognate-reflex layer is MW's curated mapping and is
    # not extended here), <chg> corrections (the corrected text only).
    #
    # Citations resolved: ṚV. only — "ṚV. 5,86,5" → the held GRETIL
    # Ṛgveda (Aufrecht) at verse grain (MwSigla's RV. work: the maṇḍala.
    # sūkta.verse numbering is edition-independent). 52,280 of the 56,138
    # ṚV. citations (@n restorations included) parse to a verse, the rest
    # name a hymn or a range and stay at document grain; "ṚV. PRĀTIŚ." (the
    # Prātiśākhya) never matches. Every other siglum is the honest-miss
    # shape — PWG's sigla (MBH., R., BHĀG. P., P. …) are a different
    # system from MW's and are not guessed onto MW's crosswalk.
    #
    # == Licence (pwgheader.xml <availability>, verbatim)
    #
    # "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All
    # rights reserved other than those granted under the Creative Commons
    # Attribution Non-Commercial Share Alike license …" — CC BY-NC-SA 3.0,
    # class nc (the mw class). The 1855–1875 print is public domain.
    class Pwg < CdslDictionary
      MANIFEST = Nabu::SourceManifest.new(
        id: "pwg",
        name: "Böhtlingk–Roth — Sanskrit-Wörterbuch, the great Petersburg dictionary (Cologne CDSL)",
        license: "CC BY-NC-SA 3.0 (pwgheader.xml: Copyright © 2014 The Sanskrit Library and Thomas Malten; " \
                 "credit: The Sanskrit Library and Thomas Malten; Cologne Digital Sanskrit Lexicon (CDSL), " \
                 "sanskrit-lexicon.uni-koeln.de)",
        license_class: "nc",
        upstream_url: "https://www.sanskrit-lexicon.uni-koeln.de/scans/PWGScan/2020/downloads/pwgxml.zip",
        parser_family: "cdsl-xml"
      )

      CODE = "pwg"
      DICTIONARY_SLUG = "pwg"
      TITLE = "Sanskrit-Wörterbuch (Böhtlingk and Roth, 1855–1875) — Sanskrit–German"
      # The German meanings are italic; a sense division often holds only
      # its number and grammar labels (CdslDictionaryParser italic_glosses).
      PARSER_OPTIONS = { citation_works: { "ṚV." => MwSigla::WORKS.fetch("RV.") }, italic_glosses: true }.freeze
    end
  end
end
