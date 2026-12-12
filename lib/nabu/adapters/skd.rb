# frozen_string_literal: true

require_relative "cdsl_dictionary"

module Nabu
  module Adapters
    # Rādhākāntadeva, *Śabdakalpadruma* (Calcutta, 1822–1858; the CDSL text
    # is the Vasu edition, Calcutta, 1886) in the Cologne CDSL digitization
    # (code SKD). A Sanskrit–Sanskrit encyclopaedic dictionary: Sanskrit
    # headwords, Sanskrit explanations quoting the kośas, śāstras and
    # purāṇas at length.
    #
    # == Upstream (read 2026-12-12)
    #
    # skdxml.zip (9,449,676 bytes, Last-Modified 2026-10-13): xml/skd.xml
    # (30 MB, 42,531 H1 records), skd.dtd, skdheader.xml, skd-meta2.txt.
    # One record = one entry.
    #
    # == Markup (what differs from MW)
    #
    # Almost the whole body is <s> SLP1 (534,216 runs) broken by the
    # print's line breaks <lb/> (447,529 — rendered as lines, the MW rule,
    # so a word hyphenated across a print line stays split as printed);
    # <C n="…"/> table-column marks and <mark n="P|H"/> section marks are
    # apparatus (skipped); <chg> corrections inside <s> render their new
    # text. No <ls>: the sources are named in the Sanskrit prose ("iti
    # medinī"), so the shelf mints no citation rows. No gloss is extracted
    # (glosses: false — the opening clause is as often gender, etymology
    # or a kośa quotation as a meaning).
    #
    # == Licence (skdheader.xml <availability>, verbatim)
    #
    # "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All
    # rights reserved other than those granted under the Creative Commons
    # Attribution Non-Commercial Share Alike license …" — CC BY-NC-SA 3.0,
    # class nc (the mw class). The 19th-century print is public domain.
    class Skd < CdslDictionary
      MANIFEST = Nabu::SourceManifest.new(
        id: "skd",
        name: "Rādhākāntadeva — Śabdakalpadruma (Cologne CDSL)",
        license: "CC BY-NC-SA 3.0 (skdheader.xml: Copyright © 2014 The Sanskrit Library and Thomas Malten; " \
                 "credit: The Sanskrit Library and Thomas Malten; Cologne Digital Sanskrit Lexicon (CDSL), " \
                 "sanskrit-lexicon.uni-koeln.de)",
        license_class: "nc",
        upstream_url: "https://www.sanskrit-lexicon.uni-koeln.de/scans/SKDScan/2020/downloads/skdxml.zip",
        parser_family: "cdsl-xml"
      )

      CODE = "skd"
      DICTIONARY_SLUG = "skd"
      TITLE = "Śabdakalpadruma (Rādhākāntadeva, 1822–1858; ed. 1886) — Sanskrit–Sanskrit"
      PARSER_OPTIONS = { glosses: false }.freeze
    end
  end
end
