# frozen_string_literal: true

require_relative "cdsl_dictionary"

module Nabu
  module Adapters
    # Tārānātha Tarkavācaspati, *Vācaspatyam* (Calcutta, 1873–1884, 6
    # vols.) in the Cologne CDSL digitization (code VCP). A Sanskrit–
    # Sanskrit dictionary (bṛhat saṃskṛtābhidhāna): Sanskrit headwords,
    # Sanskrit explanations with the grammarians' derivations and long
    # quotations.
    #
    # == Upstream (read 2026-12-12)
    #
    # vcpxml.zip (10,957,800 bytes, Last-Modified 2026-10-13): xml/vcp.xml
    # (33 MB, 50,135 H1 records), vcp.dtd, vcpheader.xml, vcp-meta2.txt.
    # One record = one entry.
    #
    # == Markup (what differs from MW)
    #
    # The SKD shape: <s> SLP1 (582,909 runs) broken by print line breaks
    # <lb/> (367,277, rendered as lines), content <div n="P"> divisions
    # (5,763), <C/> table-column marks (skipped), <chg> corrections inside
    # <s>. Gender is abbreviated in the Sanskrit itself ("pu0" puṃliṅga,
    # "avya0" avyaya). No <ls> — no citation rows; no gloss extracted
    # (glosses: false, as SKD).
    #
    # == Licence (vcpheader.xml <availability>, verbatim)
    #
    # "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All
    # rights reserved other than those granted under the Creative Commons
    # Attribution Non-Commercial Share Alike license …" — CC BY-NC-SA 3.0,
    # class nc (the mw class). The 1873–1884 print is public domain.
    class Vcp < CdslDictionary
      MANIFEST = Nabu::SourceManifest.new(
        id: "vcp",
        name: "Tārānātha Tarkavācaspati — Vācaspatyam (Cologne CDSL)",
        license: "CC BY-NC-SA 3.0 (vcpheader.xml: Copyright © 2014 The Sanskrit Library and Thomas Malten; " \
                 "credit: The Sanskrit Library and Thomas Malten; Cologne Digital Sanskrit Lexicon (CDSL), " \
                 "sanskrit-lexicon.uni-koeln.de)",
        license_class: "nc",
        upstream_url: "https://www.sanskrit-lexicon.uni-koeln.de/scans/VCPScan/2020/downloads/vcpxml.zip",
        parser_family: "cdsl-xml"
      )

      CODE = "vcp"
      DICTIONARY_SLUG = "vcp"
      TITLE = "Vācaspatyam (Tārānātha Tarkavācaspati, 1873–1884) — Sanskrit–Sanskrit"
      PARSER_OPTIONS = { glosses: false }.freeze
    end
  end
end
