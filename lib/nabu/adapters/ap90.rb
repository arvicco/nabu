# frozen_string_literal: true

require_relative "cdsl_dictionary"

module Nabu
  module Adapters
    # Vaman Shivram Apte, *The Practical Sanskrit-English Dictionary*
    # (Poona: Shiralkar, 1890, first edition) in the Cologne CDSL
    # digitization (code AP90). Sanskrit headwords, English glosses.
    #
    # == Why AP90 and not AP
    #
    # Cologne serves two Apte files. AP (apxml.zip, 28.2 MB XML, 90,851
    # records) is the FULLER one — the revised and enlarged edition of
    # 1957–1959 (Gode and Karve, Prasad Prakashan) — but its header grants
    # nothing: "Copyright © 1957-1959 Prasad Prakashan … No part of this
    # publication may be stored, transmitted, retransmitted, lent, or
    # reproduced in any form or medium without the permission of Prasad
    # Prakashan." A modern work under an explicit reservation is outside
    # what the library admits. AP90 is the 1890 first edition (public
    # domain) under the CDSL CC BY-NC-SA grant — taken.
    #
    # == Upstream (read 2026-12-12)
    #
    # ap90xml.zip (4,310,554 bytes, Last-Modified 2026-10-13):
    # xml/ap90.xml (17.2 MB, 34,882 H1 records), ap90.dtd, ap90header.xml,
    # ap90-meta2.txt. One record = one entry; the fractional L ids
    # ("902.1") are Cologne's alternate-spelling records, each its own
    # entry.
    #
    # == Markup (what differs from MW)
    #
    # <s> SLP1 Sanskrit (144,628), empty <div n="…"/> sense breaks before
    # a bold sense number (<b>1</b>), <lbinfo> line-break hyphenation data
    # (skipped), a leading bracketed etymology "[<s>na</s>. <s>ba</s>.]"
    # (stripped from the gloss, kept in the body), <ls> citations (47,381)
    # in Apte's own sigla (R., Ms., Ku., Ś. …). Citations resolved: Rv.
    # only ("Rv. 1. 191. 7." → the held GRETIL Ṛgveda at verse grain; 218
    # of 225).
    #
    # == Licence (ap90header.xml <availability>, verbatim)
    #
    # "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All
    # rights reserved other than those granted under the Creative Commons
    # Attribution Non-Commercial Share Alike license …" — CC BY-NC-SA 3.0,
    # class nc (the mw class).
    class Ap90 < CdslDictionary
      MANIFEST = Nabu::SourceManifest.new(
        id: "ap90",
        name: "Apte — The Practical Sanskrit-English Dictionary, 1890 (Cologne CDSL)",
        license: "CC BY-NC-SA 3.0 (ap90header.xml: Copyright © 2014 The Sanskrit Library and Thomas Malten; " \
                 "credit: The Sanskrit Library and Thomas Malten; Cologne Digital Sanskrit Lexicon (CDSL), " \
                 "sanskrit-lexicon.uni-koeln.de)",
        license_class: "nc",
        upstream_url: "https://www.sanskrit-lexicon.uni-koeln.de/scans/AP90Scan/2020/downloads/ap90xml.zip",
        parser_family: "cdsl-xml"
      )

      CODE = "ap90"
      DICTIONARY_SLUG = "ap90"
      TITLE = "The Practical Sanskrit-English Dictionary (Apte, 1890) — Sanskrit–English"
      PARSER_OPTIONS = { citation_works: { "Rv." => MwSigla::WORKS.fetch("RV.") } }.freeze
    end
  end
end
