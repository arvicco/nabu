# frozen_string_literal: true

module Nabu
  module Adapters
    # The TEI families' rule for a citation unit that runs over a whole
    # printed volume: it is cited page by page. Some editions declare one
    # citation level only, and that level holds hundreds of printed pages —
    # the Chronicon Paschale's chapter 2 (First1K, Dindorf's Bonn edition)
    # as 1,433,311 characters over 734 pages; Polybius' book 14 (CLLG) as
    # 1,255,472. The census of passages of 100,000 characters or more found
    # 97 such passages in first1k-greek and 97 in cllg-freed (2026-12-28).
    # The edition's own finer division there is its page break — the printed
    # page the transcription marks with <pb n="…"/> (First1K: the pb with no
    # @ed, the edition's own pagination; CLLG: the pb its header's page tree,
    # refsDecl[@n='physical'], declares).
    #
    # A unit whose text runs over more than +limit+ pages becomes one
    # passage per page, cited <unit>.p<page> (urn:cts:greekLit:tlg2371.
    # tlg001.1st1K-grc1:2.p37 — the page as the edition prints it; a column
    # tree, cb, cites <unit>.c<column>). The text before
    # the unit's first page break inside it belongs to the page the unit
    # opens on (the last page break before it); before any page break at all
    # it is page 0. A page met twice inside one unit (two volumes numbered
    # alike) takes the house :b2 belt. A unit within the limit keeps its
    # citation: the rule reads page breaks, never a character count, and
    # only a unit that crosses many pages changes.
    module TeiPageSplit
      # const: pages a citation unit may run over before it is cited page
      # by page (First1K, CLLG-freed) — every passage of 100,000 characters
      # or more that carries numbered page breaks runs over 44 pages or more
      # in First1K and 47 or more in CLLG-freed (census of 2026-12-28: 96 of
      # 97 and 94 of 97; 126 First1K leaves exceed the limit, 30 of them
      # shorter than 100,000 characters; 294 CLLG units, 200 shorter).
      SPLIT_PAGES = 40

      module_function

      # The citation component of +page+ (a pb @n, nil before any): +mark+
      # ("p" for a page, "c" for a column) and the @n as printed, its
      # whitespace and colons (the urn's own separator) folded to "_".
      def label(page, mark: "p")
        cleaned = page.to_s.strip.gsub(/[[:space:]:]+/, "_")
        "#{mark}#{cleaned.empty? ? '0' : cleaned}"
      end

      # [citation, …] for the pages of unit +citation+, in order, the house
      # :b2 belt on a page met again.
      def citations(citation, pages, mark: "p")
        seen = Hash.new(0)
        pages.map do |page|
          base = "#{citation}.#{label(page, mark: mark)}"
          count = seen[base] += 1
          count == 1 ? base : "#{base}:b#{count}"
        end
      end
    end
  end
end
