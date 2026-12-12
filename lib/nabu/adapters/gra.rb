# frozen_string_literal: true

require_relative "cdsl_dictionary"

module Nabu
  module Adapters
    # Hermann Grassmann, *Wörterbuch zum Rig-Veda* (Leipzig: F. A.
    # Brockhaus, 1873–1875) in the Cologne CDSL digitization (code GRA).
    # Vedic Sanskrit headwords (accented in key2), German glosses — the
    # complete vocabulary of the Ṛgveda with every occurrence listed.
    #
    # == Upstream (read 2026-12-12)
    #
    # graxml.zip (2,205,690 bytes, Last-Modified 2026-10-13): xml/gra.xml
    # (8.1 MB, 12,785 H1 records), gra.dtd, graheader.xml, gra-meta2.txt.
    # One record = one entry.
    #
    # == Markup (what differs from MW)
    #
    # The Sanskrit is printed IAST with accents and is untagged; the
    # headword echo is <b>kṣīrá,</b>. <div n="H|P|Pf|TS|W"> subdivide the
    # entry (major, minor, prefix, termination/suffix, whole word) — each
    # TS division lists the inflected form with its occurrences. The
    # occurrences are Grassmann's ṚV links "{164,7}" (137,970 of them):
    # hymn numbered consecutively through the Saṃhitā, then verse
    # (gra-meta2.txt). Each is minted as a citation onto the held GRETIL
    # Ṛgveda at verse grain — the conversion is CdslDictionaryParser
    # .grassmann_hymn (the Vālakhilya hymns 8.49–8.59 come last, 1018–
    # 1028; measured against the GRETIL text, see the parser). A link
    # whose corrected form sits inside a <chg> correction spans text nodes
    # and is not minted (a handful); the body text keeps every link as
    # printed. The few <ls> citations (2,627: AV., SV., VS., Prāt. …) are
    # the honest-miss shape.
    #
    # == Licence (graheader.xml <availability>, verbatim)
    #
    # "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All
    # rights reserved other than those granted under the Creative Commons
    # Attribution Non-Commercial Share Alike license …" — CC BY-NC-SA 3.0,
    # class nc (the mw class). The 1873–1875 print is public domain.
    class Gra < CdslDictionary
      MANIFEST = Nabu::SourceManifest.new(
        id: "gra",
        name: "Grassmann — Wörterbuch zum Rig-Veda (Cologne CDSL)",
        license: "CC BY-NC-SA 3.0 (graheader.xml: Copyright © 2014 The Sanskrit Library and Thomas Malten; " \
                 "credit: The Sanskrit Library and Thomas Malten; Cologne Digital Sanskrit Lexicon (CDSL), " \
                 "sanskrit-lexicon.uni-koeln.de)",
        license_class: "nc",
        upstream_url: "https://www.sanskrit-lexicon.uni-koeln.de/scans/GRAScan/2020/downloads/graxml.zip",
        parser_family: "cdsl-xml"
      )

      CODE = "gra"
      DICTIONARY_SLUG = "gra"
      TITLE = "Wörterbuch zum Rig-Veda (Grassmann, 1873–1875) — Vedic Sanskrit–German"
      PARSER_OPTIONS = { rv_links: true }.freeze
    end
  end
end
