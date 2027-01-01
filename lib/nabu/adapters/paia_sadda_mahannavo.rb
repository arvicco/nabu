# frozen_string_literal: true

require_relative "dsal_dictionary"

module Nabu
  module Adapters
    # Hargovind Das T. Sheth, Pāia-sadda-mahaṇṇavo (Calcutta, 1923–1928),
    # the Prakrit–Hindi dictionary, as the Prakrit dictionary shelf
    # `paia-sadda-mahannavo`, from the Digital Dictionaries of South Asia
    # (dsal.uchicago.edu/dictionaries/sheth), page by print page
    # (DsalDictionary, DsalFetch).
    #
    # == Delivery grains (read 2027-01-01)
    #
    # The site serves the search form and its result lists
    # (sheth_query.py?qs=…), the print pages (sheth_query.py?page=n), the
    # front matter (a PDF) and the four volumes as PDFs
    # (sheth-volume1–4.pdf), and an autocomplete. TAKEN: the print pages,
    # 1–952 (page 952, hōrā …, is the last; 953 on answer "Please click next
    # to see digital content for this page." — skipped by rule, pinned in
    # the fixture). Rejected, never fetched: search lists, the PDFs (page
    # images of the same print), front matter, autocomplete.
    #
    # Reconciliation: no entry count is stated. Page 1 carries 22 entries,
    # 900 41, 950 52 (probes of 2027-01-01); at some 40 a page the 952
    # pages hold roughly 38,000 entries; the first sync's count is the
    # number of record.
    #
    # == The entry (pages 1, 900, 952) — DSAL's own markup
    #
    #   <hw><b>सिंह</b> <b>siṃha</b></hw> <category udpos="">पुं</category>
    #   <etymology>सिंह</etymology> <definition language="HIN">१ श्वापग पशु-विशेष …
    #   <reference>(प्रासू १५४; १६९)</reference></definition> …
    #
    # - the headword block: Devanagari and DSAL's transliteration in pairs
    #   of bold runs; the first Devanagari run is the headword, the others →
    #   `variants`, the Latin runs → `romanization`;
    # - <category> → `grammar` verbatim (the print's Hindi abbreviations)
    #   and `pos`/`gender`: पुं masculine, स्त्री feminine, न neuter, पुंन
    #   masculine and neuter, पुंस्त्री masculine and feminine (nouns); वि
    #   adjective; अ indeclinable; सक
    #   transitive and अक intransitive (verbs);
    # - <etymology> → the Sanskrit correspondent the print gives
    #   (`sanskrit`, verbatim), or दे → `desya` (a dēśya word, no Sanskrit
    #   correspondent);
    # - <var> ("देखो च" — "see च") → `see` verbatim;
    # - each <definition> → a sense, its Devanagari numeral the label (१,
    #   २ …), its Hindi text the gloss (the <reference> sigla stay in the
    #   body); an entry without definitions has one sense, its text.
    #
    # Declared coarse: the glosses are Hindi, as printed; the reference
    # sigla (the Prakrit works cited) are kept in the body only.
    class PaiaSaddaMahannavo < DsalDictionary
      DICTIONARY = "sheth"
      SLUG = "paia-sadda-mahannavo"
      LANGUAGE = "pra"
      TITLE = "Sheth, Pāia-sadda-mahaṇṇavo (1923–1928) — Digital Dictionaries of South Asia"
      # const: the last print page that carries entries, found by probing the page query 2027-01-01
      LAST_PAGE = 952

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Sheth, Pāia-sadda-mahaṇṇavo, a Prakrit–Hindi dictionary (1923–1928), from the Digital " \
              "Dictionaries of South Asia",
        license: "No licence stated — the dictionary's page (dsal.uchicago.edu/dictionaries/sheth, read " \
                 "2027-01-01) carries no licence line, unlike the site's Creative Commons dictionaries; the " \
                 "print is Hargovind Das T. Sheth's of 1923–1928 (the author died in 1941). Acquired and " \
                 "credited as a pre-1930 print.",
        license_class: "attribution",
        upstream_url: "https://dsal.uchicago.edu/dictionaries/sheth/",
        parser_family: "dsal-pages",
        credit: "Hargovind Das T. Sheth, Pāia-sadda-mahaṇṇavo (Calcutta, 1923–1928); the Digital Dictionaries " \
                "of South Asia, University of Chicago (dsal.uchicago.edu)."
      )

      def self.manifest = MANIFEST

      # The print's grammar abbreviations → [part of speech, gender].
      CATEGORIES = {
        "पुं" => %w[noun m], "स्त्री" => %w[noun f], "न" => %w[noun n], "पुंन" => ["noun", "m n"],
        "पुंस्त्री" => ["noun", "m f"],
        "वि" => ["adjective", nil], "अ" => ["indeclinable", nil], "सक" => ["verb", nil], "अक" => ["verb", nil]
      }.freeze
      TRANSITIVITY = { "सक" => "tr", "अक" => "intr" }.freeze
      DESYA = "दे"
      DEVANAGARI = /\p{Devanagari}/
      NUMERAL = /\A([०-९]+)\s*/
      # The print's brace joining grouped spellings ("सिकता, सिकया }").
      GROUP_BRACE = /\A[\s}]+/

      private

      def read_entry(html)
        _before, hw, after = split_hw(html)
        native, latin = elements(hw, "b").partition { |run| run.match?(DEVANAGARI) }
        category = elements(after, "category").first
        etymology = elements(after, "etymology").first
        pos, gender = CATEGORIES[category]
        annotations = {
          "variants" => native.drop(1), "grammar" => category, "pos" => pos, "gender" => gender,
          "transitivity" => TRANSITIVITY[category], "sanskrit" => etymology == DESYA ? nil : etymology,
          "desya" => etymology == DESYA ? true : nil, "see" => elements(after, "var").first
        }
        Reading.new(headword: native.first || strip_tags(hw), romanizations: latin, annotations: annotations,
                    senses: senses(after))
      end

      def senses(after)
        fragment = Nokogiri::HTML::DocumentFragment.parse(after)
        definitions = fragment.css("definition")
        if definitions.empty?
          fragment.css("category, etymology, var, reference").each(&:remove)
          return [[nil, fragment.text.sub(GROUP_BRACE, "")]]
        end

        definitions.map do |definition|
          definition.css("reference").each(&:remove)
          text = squish(definition.text).to_s
          [text[NUMERAL, 1], text.sub(NUMERAL, "")]
        end
      end
    end
  end
end
