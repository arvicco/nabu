# frozen_string_literal: true

require_relative "dsal_dictionary"

module Nabu
  module Adapters
    # Hermann Gundert, A Malayalam and English Dictionary (Mangalore:
    # C. Stolz, Basel Mission Book & Tract Depository, 1872) as the
    # Malayalam dictionary shelf `gundert`, from the Digital Dictionaries of
    # South Asia (dsal.uchicago.edu/dictionaries/gundert), page by print
    # page (DsalDictionary, DsalFetch).
    #
    # == Delivery grains (read 2027-01-01)
    #
    # The site serves the search form and its result lists
    # (gundert_query.py?qs=…), the print pages (gundert_query.py?page=n),
    # the front matter (a PDF) and an autocomplete. TAKEN: the print pages,
    # 1–1082 (page 1082, hōmam …, is the last that carries entries; 1083 on
    # answer "Please click next to see digital content for this page." —
    # skipped by rule, pinned in the fixture). Rejected, never fetched:
    # search lists, front matter, autocomplete.
    #
    # Reconciliation: no entry count is stated. Page 1 carries 13 entries,
    # 800 6, 1000 4, 1025 18, 1050 9, 1075 2, 1082 15 (probes of
    # 2027-01-01): Gundert's articles are long and run their derivatives on
    # (see below), so at some 10 a page the 1,082 pages hold roughly 11,000
    # DSAL entries; the first sync's count is the number of record.
    #
    # == The entry (pages 1, 1000, 1082)
    #
    #   <hw><b>അംശം</b> <b>aṃśam</b></hw> <tran>amšam</tran> S. 1. Share, part. …
    #   <hw><b>ഹ്യഃ</b> <b>hyaḥ</b></hw> <tran>hyas</tran> S. (G. chthes, L. heri). Yesterday.
    #
    # - the headword block: the Malayalam headword and DSAL's transliteration
    #   (which is sometimes garbled, "vō̄ḍhaാ"); <tran> after it is
    #   Gundert's own printed transliteration. Both → `romanization`
    #   (Gundert's first);
    # - "S." after it (the print's mark of a Sanskrit word) → `origin`
    #   Sanskrit and `loan_source`; the parenthesis after the mark
    #   ("(G. chthes, L. heri)", "(അംശം)") → `etymology` verbatim;
    # - senses: Gundert numbers them "1. … 2. …" inside the article's first
    #   paragraph; an unnumbered article has one sense.
    #
    # Declared coarse: Gundert runs derived words on under the head word,
    # each a paragraph of its own (<span class="new_p">: വൈശ്യബ്രാഹ്മണര്‍
    # under വൈശ്യന്‍); DSAL keys them inside the head's entry, and so does
    # this shelf — they are in the body, line by line, but are not keyed
    # as headwords.
    class Gundert < DsalDictionary
      DICTIONARY = "gundert"
      SLUG = "gundert"
      LANGUAGE = "mal"
      TITLE = "Gundert, A Malayalam and English Dictionary (1872) — Digital Dictionaries of South Asia"
      # const: the last print page that carries entries, found by probing the page query 2027-01-01
      LAST_PAGE = 1082

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Gundert, A Malayalam and English Dictionary (1872), from the Digital Dictionaries of South Asia",
        license: "No licence stated — the dictionary's page (dsal.uchicago.edu/dictionaries/gundert, read " \
                 "2027-01-01) carries no licence line, unlike the site's Creative Commons dictionaries; the " \
                 "print is Hermann Gundert's of 1872 (he died in 1893), in the public domain. Acquired and " \
                 "credited.",
        license_class: "attribution",
        upstream_url: "https://dsal.uchicago.edu/dictionaries/gundert/",
        parser_family: "dsal-pages",
        credit: "H. Gundert, A Malayalam and English Dictionary (Mangalore, 1872); the Digital Dictionaries of " \
                "South Asia, University of Chicago (dsal.uchicago.edu)."
      )

      def self.manifest = MANIFEST

      MALAYALAM = /\p{Malayalam}/
      SANSKRIT_MARK = /\AS\.\s*/
      SENSE_NUMBER = /(?:(?<=\s)|\A)(\d+)\.\s+(?=\S)/

      private

      def read_entry(html)
        _before, hw, after = split_hw(html)
        native, latin = elements(hw, "b").partition { |run| run.match?(MALAYALAM) }
        printed = elements(after, "tran").first
        first = after.split('<span class="new_p">', 2).first.to_s
        rest = squish(strip_tags(first.sub(%r{<tran>.*?</tran>}m, ""))).to_s
        sanskrit = rest.match?(SANSKRIT_MARK)
        rest = rest.sub(SANSKRIT_MARK, "")
        etymology, rest = leading_group(rest)
        rest = rest.sub(/\A[\s.,]+/, "")
        annotations = { "origin" => sanskrit ? "Sanskrit" : nil, "loan_source" => sanskrit ? "Sanskrit" : nil,
                        "etymology" => squish(etymology), "printed_transliteration" => printed }
        Reading.new(headword: native.first || strip_tags(hw), romanizations: [printed, *latin].compact,
                    annotations: annotations, senses: numbered_senses(rest, SENSE_NUMBER))
      end
    end
  end
end
