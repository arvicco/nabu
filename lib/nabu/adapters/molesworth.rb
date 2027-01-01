# frozen_string_literal: true

require_relative "dsal_dictionary"

module Nabu
  module Adapters
    # J. T. Molesworth, A Dictionary, Marathi and English (second edition,
    # Bombay, 1857) as the Marathi dictionary shelf `molesworth`, from the
    # Digital Dictionaries of South Asia (dsal.uchicago.edu/dictionaries/
    # molesworth), page by print page (DsalDictionary, DsalFetch).
    #
    # == Delivery grains (read 2027-01-01)
    #
    # The site serves the search form and its result lists
    # (molesworth_query.py?qs=…), the print pages (molesworth_query.py?
    # page=n), the page images, the front matter (two PDFs) and an
    # autocomplete. TAKEN: the print pages, 1–920 (page 919 closes the
    # alphabet; page 920 carries the supplementary words vāḍhaāviñja … ; 921
    # on answer "Please click next to see digital content for this page." —
    # skipped by rule, pinned in the fixture). Rejected, never fetched:
    # search lists, images, front matter, autocomplete.
    #
    # Reconciliation: no entry count is stated. Page 1 carries 33 entries,
    # 919 71, 920 54 (probes of 2027-01-01); at some 50–70 a page the 920
    # pages hold roughly 50,000–60,000 entries; the first sync's count is
    # the number of record.
    #
    # == The entry (pages 1, 919, 920)
    #
    #   <hw><b>अईन</b> <b>aīna</b></hw> <i>f</i> (<pa>آئین</pa> P) Good behaviour …
    #   <hw><b>पददोष</b> <b>padadōṣa</b></hw> <i>m</i> S A blemish …
    #
    # - the headword block: Devanagari and DSAL's transliteration in pairs
    #   of bold runs; several pairs where the print groups spellings
    #   (पुर्वेट, पुर्वेठ, पूर्वेट) — the first Devanagari run is the
    #   headword, the others → `variants`, every Latin run → `romanization`;
    # - the grammar in italics after the headword (m, f, n, a, ad, v t, v i,
    #   m f, n unc …) → `grammar` verbatim, `pos` (m f n → noun, a →
    #   adjective, ad → adverb, v → verb) and `gender`;
    # - a capital letter after the grammar (S, C …) → `mark` verbatim (the
    #   print's source or region mark; its key is in the front matter PDF,
    #   not read here);
    # - the parenthesis after the grammar ("(<pa>آئین</pa> P)", "(<d>आयुध</d>
    #   S)", "(Or पायळा)") → `etymology` verbatim;
    # - senses: Molesworth numbers the second and later senses with a bare
    #   figure ("… ploughboy. 2 That is become of age …"); the text before
    #   the first is sense 1.
    #
    # Declared coarse: the phrases and proverbs of an article stay in the
    # body. The Devanagari variants do not reach the entry through `define`.
    class Molesworth < DsalDictionary
      DICTIONARY = "molesworth"
      SLUG = "molesworth"
      LANGUAGE = "mar"
      TITLE = "Molesworth, A Dictionary, Marathi and English (1857) — Digital Dictionaries of South Asia"
      # const: the last print page that carries entries, found by probing the page query 2027-01-01
      LAST_PAGE = 920

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Molesworth, A Dictionary, Marathi and English (1857), from the Digital Dictionaries of South Asia",
        license: "CC BY-NC-ND 2.0 — the dictionary's page (dsal.uchicago.edu/dictionaries/molesworth, read " \
                 "2027-01-01): \"This work is licensed under a Creative Commons License.\", linking " \
                 "creativecommons.org/licenses/by-nc-nd/2.0/. Held non-commercially and unaltered (the " \
                 "canonical tree is the served pages; entries keep the text as served).",
        license_class: "nc",
        upstream_url: "https://dsal.uchicago.edu/dictionaries/molesworth/",
        parser_family: "dsal-pages",
        credit: "J. T. Molesworth, A Dictionary, Marathi and English, 2nd ed. (Bombay, 1857); the Digital " \
                "Dictionaries of South Asia, University of Chicago (dsal.uchicago.edu)."
      )

      def self.manifest = MANIFEST

      POS_NAMES = { "m" => "noun", "f" => "noun", "n" => "noun", "a" => "adjective", "ad" => "adverb",
                    "v" => "verb", "prep" => "preposition", "conj" => "conjunction", "inter" => "interjection",
                    "pron" => "pronoun" }.freeze
      DEVANAGARI = /\p{Devanagari}/
      # A mark letter stands alone before a capital, a parenthesis or a
      # figure ("S A blemish", "C Hay."); "A vulgar way …" is the article.
      MARK = /\A([A-Z])\s+(?=[\p{Lu}(\d])/
      SENSE_NUMBER = /(?<=[.;!?])\s+(\d+)\s+(?=\S)/

      private

      def read_entry(html)
        _before, hw, after = split_hw(html)
        runs = elements(hw, "b")
        native, latin = runs.partition { |run| run.match?(DEVANAGARI) }
        grammar = after[%r{\A\s*<i>(.*?)</i>}m, 1]
        rest = grammar ? after.sub(%r{\A\s*<i>.*?</i>}m, "") : after
        rest = squish(strip_tags(rest)).to_s.sub(/\A[.,:]\s*/, "")
        mark = rest[MARK, 1]
        rest = rest.sub(/\A[A-Z]\s+/, "") if mark
        etymology, rest = leading_group(rest)
        annotations = { "variants" => native.drop(1), "grammar" => squish(grammar), "mark" => mark,
                        "etymology" => squish(etymology) }.merge(grammar_facets(squish(grammar)))
        Reading.new(headword: native.first || strip_tags(hw), romanizations: latin,
                    annotations: annotations, senses: numbered_senses(rest.strip, SENSE_NUMBER))
      end

      def grammar_facets(grammar)
        return {} unless grammar

        tokens = grammar.split(/[\s.]+/)
        genders = tokens.select { |token| %w[m f n].include?(token) }
        { "pos" => POS_NAMES[tokens.first], "gender" => genders.empty? ? nil : genders.join(" ") }
      end
    end
  end
end
