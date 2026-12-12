# frozen_string_literal: true

require_relative "cdsl_dictionary"

module Nabu
  module Adapters
    # Franklin Edgerton, *Buddhist Hybrid Sanskrit Grammar and Dictionary*,
    # vol. II: Dictionary (New Haven: Yale University Press, 1953) in the
    # Cologne CDSL digitization (code BHS; the slug is bhsd so the shelf is
    # never confused with the Hebrew Bible's BHS/bhsa). Sanskrit headwords,
    # English glosses.
    #
    # == Upstream (read 2026-12-12)
    #
    # bhsxml.zip (2,608,101 bytes, Last-Modified 2026-10-13): xml/bhs.xml
    # (9.8 MB, 17,839 H1 records — exactly the 17,839 `<L>` records of
    # csl-orig v02/bhs/bhs.txt), bhs.dtd, bhsheader.xml, bhs-meta2.txt.
    # One record = one entry; no H2–H4.
    #
    # == Markup (what differs from MW)
    #
    # The Sanskrit of the prose is printed IAST, untagged (only the key
    # block is SLP1); headwords are echoed in <b>. A citation is a siglum
    # <ls>Mv</ls> followed by its locus in a sibling <span class='ls'>
    # (54,329 spans) — joined into one label ("Mv ii.80.8"). A bare span
    # with no siglum before it (Edgerton's "id. 228.5", "similarly 57.8")
    # stays text: inheriting the previous siglum would guess at volume
    # numbers. <lang> names the comparison language (Pali 7,162, Skt.
    # 5,819, Tib. 2,759 …); <tib> carries Tibetan in Wylie. No cited work
    # is mapped to a held document yet (the Buddhist Sanskrit texts it
    # cites by Mv/Mvy/LV/Divy/SP sigla are cited in Senart's/Lefmann's/
    # Cowell–Neil's page.line numbering, not a numbering any held edition
    # carries) — every citation row is the honest-miss shape.
    #
    # == Licence (bhsheader.xml <availability>, verbatim)
    #
    # "Copyright © 2014 The Sanskrit Library and Thomas Malten" / "All
    # rights reserved other than those granted under the Creative Commons
    # Attribution Non-Commercial Share Alike license available in full at
    # //creativecommons.org/licenses/by-nc-sa/3.0/legalcode, and summarized
    # at //creativecommons.org/licenses/by-nc-sa/3.0/. Permission is
    # granted to build upon this work non-commercially, as long as credit
    # is explicitly acknowledged exactly as described herein, and
    # derivative work is distributed under the same license." →
    # CC BY-NC-SA 3.0, class nc (the mw class).
    class Bhsd < CdslDictionary
      MANIFEST = Nabu::SourceManifest.new(
        id: "bhsd",
        name: "Edgerton — Buddhist Hybrid Sanskrit Dictionary (Cologne CDSL)",
        license: "CC BY-NC-SA 3.0 (bhsheader.xml: Copyright © 2014 The Sanskrit Library and Thomas Malten; " \
                 "credit: The Sanskrit Library and Thomas Malten; Cologne Digital Sanskrit Lexicon (CDSL), " \
                 "sanskrit-lexicon.uni-koeln.de)",
        license_class: "nc",
        upstream_url: "https://www.sanskrit-lexicon.uni-koeln.de/scans/BHSScan/2020/downloads/bhsxml.zip",
        parser_family: "cdsl-xml"
      )

      CODE = "bhs"
      DICTIONARY_SLUG = "bhsd"
      TITLE = "Buddhist Hybrid Sanskrit Dictionary (Edgerton, 1953) — Sanskrit–English"
      PARSER_OPTIONS = { locus_spans: true }.freeze
    end
  end
end
