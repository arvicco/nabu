# frozen_string_literal: true

require_relative "cdsl_dictionary"

module Nabu
  module Adapters
    # Otto Böhtlingk, *Sanskrit-Wörterbuch in kürzerer Fassung* (St.
    # Petersburg: Kaiserliche Akademie der Wissenschaften, 1879–1889, 7
    # parts) — the shorter Petersburg dictionary — in the Cologne CDSL
    # digitization (code PW). Sanskrit headwords, German glosses.
    #
    # == Upstream (read 2026-12-12)
    #
    # pwxml.zip (8,348,868 bytes, Last-Modified 2026-10-13): xml/pw.xml
    # (46.5 MB, 170,556 H1 records), pw.dtd, pwheader.xml, pw-meta2.txt.
    # One record = one entry.
    #
    # == Markup (what differs from MW)
    #
    # The PWG vocabulary (<s>, <is>, <ls> with @n on 11,272, <div n="…">,
    # <lex>, <chg>); PW cites far less than PWG (109,634 <ls>) and its
    # commonest sigla are catalogue and anthology references (Chr., OPP.
    # CAT., Spr.). Citations resolved: ṚV. only, as in PWG (1,100 of 1,713
    # ṚV. citations parse to a verse; many PW ṚV. references
    # name a hymn only, "ṚV. 10,116", and stay at document grain).
    #
    # == Licence (pwheader.xml <availability>, verbatim)
    #
    # "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All
    # rights reserved other than those granted under the Creative Commons
    # Attribution Non-Commercial Share Alike license …" — CC BY-NC-SA 3.0,
    # class nc (the mw class). The 1879–1889 print is public domain.
    class Pw < CdslDictionary
      MANIFEST = Nabu::SourceManifest.new(
        id: "pw",
        name: "Böhtlingk — Sanskrit-Wörterbuch in kürzerer Fassung (Cologne CDSL)",
        license: "CC BY-NC-SA 3.0 (pwheader.xml: Copyright © 2014 The Sanskrit Library and Thomas Malten; " \
                 "credit: The Sanskrit Library and Thomas Malten; Cologne Digital Sanskrit Lexicon (CDSL), " \
                 "sanskrit-lexicon.uni-koeln.de)",
        license_class: "nc",
        upstream_url: "https://www.sanskrit-lexicon.uni-koeln.de/scans/PWScan/2020/downloads/pwxml.zip",
        parser_family: "cdsl-xml"
      )

      CODE = "pw"
      DICTIONARY_SLUG = "pw"
      TITLE = "Sanskrit-Wörterbuch in kürzerer Fassung (Böhtlingk, 1879–1889) — Sanskrit–German"
      # The German meanings are italic; a sense division often holds only
      # its number and grammar labels (CdslDictionaryParser italic_glosses).
      PARSER_OPTIONS = { citation_works: { "ṚV." => MwSigla::WORKS.fetch("RV.") }, italic_glosses: true }.freeze
    end
  end
end
