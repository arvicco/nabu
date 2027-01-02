# frozen_string_literal: true

require_relative "dsal_dictionary"

module Nabu
  module Adapters
    # Francis Joseph Steingass, A Comprehensive Persian-English Dictionary,
    # including the Arabic words and phrases to be met with in Persian
    # literature (London: Routledge & K. Paul, 1892) as the Persian
    # dictionary shelf `steingass`, from the Digital Dictionaries of South
    # Asia (dsal.uchicago.edu/dictionaries/steingass), page by print page
    # (DsalDictionary, DsalFetch).
    #
    # == Delivery grains (read 2027-01-01)
    #
    # The site serves the search form and its result lists
    # (steingass_query.py?qs=…), the print pages (steingass_query.py?page=n),
    # the page images (images/P-nnnn.jpg), the preface (new_frontmatter.html)
    # and an autocomplete. TAKEN: the print pages, 1–1539 (page 1539,
    # yahyahat … yayan, is the last; 1540 on answer "Please click next to
    # see digital content for this page." — skipped by rule, pinned in the
    # fixture). Rejected, never fetched: search lists, images, preface,
    # autocomplete.
    #
    # Reconciliation: no entry count is stated. Page 1500 carries 55
    # entries, page 1 two (the alif articles), 1539 16 (probes of
    # 2027-01-01); at some 45 a page the 1,539 pages hold roughly 65,000
    # entries; the first sync's count is the number of record.
    #
    # == The entry (pages 1, 1500, 1539)
    #
    #   A <hw><pa>هسد</pa> <i>hasad</i></hw> , A lion; strong, strenuous. …
    #   <hw><pa>هشت</pa> <i>hasht</i></hw> (S. <i>ashṭan</i>), Eight; — …
    #
    # - the origin letter before the headword — Steingass's preface:
    #   "Words of foreign origin are indicated by capital initials …, as A.
    #   for Arabic, G. for Greek, H. for Hindī, M. for Mongolian, T. for
    #   Turkish, R. for Russian. Where merely an Arabic element … combines
    #   with the Persian … a small a has been prefixed" → `origin` (a small
    #   letter: "Arabic element"); a capital also → `loan_source`. An
    #   unmarked word is Persian by the preface's rule, and is left so;
    # - the headword in Perso-Arabic script (<pa>) → the headword (DSAL
    #   keys some Arabic letters as presentation forms with joiners, هس‍ﮩ‍اس —
    #   kept as served); the transliteration(s) (<i>, "hasak, hask") →
    #   `romanization`; a grammar note inside the headword block ("(v.n. of
    #   هسهس)") → `grammar`;
    # - a parenthesis after the headword ("(S. ashṭan)") → `etymology`;
    # - the definition to its first " — " → the one sense.
    #
    # Declared coarse: Steingass numbers no senses; the phrases after " — "
    # stay in the body. A headword DSAL keys with presentation forms is
    # reached by `define` only through its transliteration.
    class Steingass < DsalDictionary
      DICTIONARY = "steingass"
      SLUG = "steingass"
      LANGUAGE = "fas"
      TITLE = "Steingass, A Comprehensive Persian-English Dictionary (1892) — Digital Dictionaries of South Asia"
      # const: the last print page that carries entries, found by probing the page query 2027-01-01
      LAST_PAGE = 1539

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Steingass, A Comprehensive Persian-English Dictionary (1892), from the Digital Dictionaries of " \
              "South Asia",
        license: "CC BY-NC-ND 2.0 — the dictionary's page (dsal.uchicago.edu/dictionaries/steingass, read " \
                 "2027-01-01): \"This work is licensed under a Creative Commons License.\", linking " \
                 "creativecommons.org/licenses/by-nc-nd/2.0/. Held non-commercially and unaltered (the " \
                 "canonical tree is the served pages; entries keep the text as served).",
        license_class: "nc",
        upstream_url: "https://dsal.uchicago.edu/dictionaries/steingass/",
        parser_family: "dsal-pages",
        credit: "F. Steingass, A Comprehensive Persian-English Dictionary (London, 1892); the Digital " \
                "Dictionaries of South Asia, University of Chicago (dsal.uchicago.edu)."
      )

      def self.manifest = MANIFEST

      # The preface's capital initials.
      ORIGINS = { "A" => "Arabic", "G" => "Greek", "H" => "Hindi", "M" => "Mongolian", "T" => "Turkish",
                  "R" => "Russian" }.freeze

      private

      def read_entry(html)
        before, hw, after = split_hw(html)
        mark = squish(strip_tags(before.gsub(%r{<c>.*?</c>}m, "")))
        mark = nil unless mark&.match?(/\A[A-Za-z]\z/)
        origin = mark && (ORIGINS[mark] || (ORIGINS[mark.upcase] && "#{ORIGINS[mark.upcase]} element"))
        rest = squish(strip_tags(after)).to_s.sub(/\A,\s*/, "")
        etymology, rest = leading_group(rest)
        rest = rest.sub(/\A\s*,?\s*/, "")
        hw_note = squish(strip_tags(hw)).to_s[/\(([^)]*)\)\s*\z/, 1]
        annotations = { "origin" => origin || mark, "etymology" => squish(etymology), "grammar" => hw_note,
                        "loan_source" => mark && ORIGINS[mark] }
        romanizations = elements(hw, "i").flat_map { |roman| roman.split(/,\s*/) }
        Reading.new(headword: elements(hw, "pa").first || strip_tags(hw), romanizations: romanizations,
                    annotations: annotations, senses: [[nil, rest.split(/\s—\s/, 2).first]])
      end
    end
  end
end
