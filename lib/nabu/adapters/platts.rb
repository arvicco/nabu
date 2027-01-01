# frozen_string_literal: true

require_relative "dsal_dictionary"

module Nabu
  module Adapters
    # John T. Platts, A Dictionary of Urdū, Classical Hindī, and English
    # (London: W. H. Allen & Co., 1884) as the Urdu dictionary shelf
    # `platts`, from the Digital Dictionaries of South Asia
    # (dsal.uchicago.edu/dictionaries/platts; data "most recently updated in
    # June 2024"), page by print page (DsalDictionary, DsalFetch).
    #
    # == Delivery grains (read 2027-01-01)
    #
    # The site serves: the search form and its result lists
    # (platts_query.py?qs=…), the print pages (platts_query.py?page=n, every
    # entry of the page), the page images (page_images/nnnn.jpg), the
    # front matter (PDF and an abbreviations page), an autocomplete and a
    # transliteration service. TAKEN: the print pages, 1–1254 (page 1254,
    # yoṅ … ye-ī, is the last that carries entries; 1255 on answer "Please
    # click next to see digital content for this page." — such a page is
    # skipped by rule and pinned in the fixture). Rejected, never fetched:
    # search lists (the pages carry the same entries, each once), images,
    # front matter, the services.
    #
    # Reconciliation: neither the print nor DSAL states an entry count. Page
    # 392 carries 41 entries, 1100 37, 1200 51, 1250 51, 1253 57 (probes of
    # 2027-01-01): about 45 a page, so the 1,254 pages hold roughly 55,000
    # entries; the first sync's count is the number of record.
    #
    # == The entry (pages 1, 392, 1254)
    #
    #   S <hw><pa>جنگم</pa> <d>जङ्गम</d> <i>jangam</i></hw> , adj. & s.m. Moving …
    #   H <hw><pa>جنگ</pa> <d>जुंग</d> <i>jung</i></hw> [fr. S. <d>युज्</d>], s.f. Emotion …
    #
    # - the origin letter before the headword — Platts's key (front
    #   matter, "Abbreviations"): A. Arabic, H. Hindūstānī or Hindī, P.
    #   Persian, S. Sanskrit, T. Turkish → `origin`; A, P, S, T (the
    #   borrowed strata) also → `loan_source`;
    # - the headword in Perso-Arabic script (<pa>) → the headword (the
    #   dictionary's order and the Urdu word); the Devanagari spelling(s)
    #   (<d>) → `devanagari`; the transliteration(s) (<i>) → `romanization`
    #   (jangam; "yoṅ, or joṅ" gives both);
    # - an etymology in brackets (or a parenthesis: "(fr. jang)") after the
    #   headword → `etymology` verbatim;
    # - the grammar (s.m., s.f., adj. & s.m., v.t., v.n., part., prop. n. …)
    #   → `grammar` verbatim, `pos` (the first label named) and `gender`;
    # - an equivalent headword printed beside it ("= S jingī") →
    #   `equivalent` verbatim;
    # - the definition to its first " — " (the phrases and compounds that
    #   follow stay in the body) → the one sense.
    #
    # Declared coarse: Platts prints no numbered senses; the compounds and
    # phrases of an article (— jang-āzmūda …) are not keyed (the body holds
    # them). A Devanagari spelling does not reach the entry through
    # `define` (only the Perso-Arabic headword and the transliteration do).
    class Platts < DsalDictionary
      DICTIONARY = "platts"
      SLUG = "platts"
      LANGUAGE = "urd"
      TITLE = "Platts, A Dictionary of Urdū, Classical Hindī, and English (1884) — Digital Dictionaries of " \
              "South Asia"
      # const: the last print page that carries entries, found by probing the page query 2027-01-01
      LAST_PAGE = 1254

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Platts, A Dictionary of Urdū, Classical Hindī, and English (1884), from the Digital Dictionaries " \
              "of South Asia",
        license: "CC BY-NC-ND 2.0 — the dictionary's page (dsal.uchicago.edu/dictionaries/platts, read " \
                 "2027-01-01): \"This work is licensed under a Creative Commons License.\", linking " \
                 "creativecommons.org/licenses/by-nc-nd/2.0/. Held non-commercially and unaltered (the " \
                 "canonical tree is the served pages; entries keep the text as served).",
        license_class: "nc",
        upstream_url: "https://dsal.uchicago.edu/dictionaries/platts/",
        parser_family: "dsal-pages",
        credit: "John T. Platts, A Dictionary of Urdū, Classical Hindī, and English (London, 1884); the Digital " \
                "Dictionaries of South Asia, University of Chicago (dsal.uchicago.edu)."
      )

      def self.manifest = MANIFEST

      # Platts's origin letters (front matter, "Abbreviations").
      ORIGINS = { "A" => "Arabic", "H" => "Hindustani", "P" => "Persian", "S" => "Sanskrit",
                  "T" => "Turkish" }.freeze
      # The borrowed strata among them → [code, reflex label].
      LOANS = { "A" => %w[ara A.], "P" => %w[fas P.], "S" => %w[san S.], "T" => %w[ota T.] }.freeze
      # An equivalent headword Platts prints beside the entry's own ("= S
      # <pa>جنگي</pa> <d>जिंङ्गी</d> <i>jingī</i>,").
      EQUIVALENT = %r{<span class = "equivalentHW">(.*?)</span>}m
      GRAMMAR_LABEL = /s\.\s?m\.\s?f\.|s\.\s?m\.|s\.\s?f\.|prop\.\s?n\.|pron\.\s?adv\.|adj\.|adv\.|v\.\s?t\.|
                       v\.\s?n\.|part\.|pron\.|conj\.|intj\.|prep\.|postpn\.|postp\.|num\.|n\./x
      GRAMMAR = /\A(?<grammar>(?:#{GRAMMAR_LABEL})(?:\s*(?:&|and|or)\s*(?:#{GRAMMAR_LABEL}))*
                 (?:\s*pl\.)?(?:\s*\([^)]*\))?)[,.]?\s*/x
      POS_NAMES = {
        "s.m.f." => "noun", "s.m." => "noun", "s.f." => "noun", "prop.n." => "proper noun",
        "pron.adv." => "pronominal adverb", "adj." => "adjective", "adv." => "adverb", "v.t." => "verb",
        "v.n." => "verb", "part." => "participle", "pron." => "pronoun", "conj." => "conjunction",
        "intj." => "interjection", "prep." => "preposition", "postpn." => "postposition",
        "postp." => "postposition", "num." => "numeral", "n." => "noun"
      }.freeze
      GENDERS = { "s.m.f." => "m f", "s.m." => "m", "s.f." => "f" }.freeze

      private

      def read_entry(html)
        before, hw, after = split_hw(html)
        origin = squish(strip_tags(before))
        origin = nil unless origin&.match?(/\A[A-Z]\z/)
        equivalents = after.scan(EQUIVALENT).flatten.filter_map { |span| squish(strip_tags(span))&.delete_suffix(",") }
        after = after.gsub(EQUIVALENT, "")
        rest = squish(strip_tags(after)).to_s.sub(/\A,\s*/, "")
        etymology, rest = leading_group(rest)
        rest = rest.sub(/\A\s*,?\s*/, "")
        grammar = rest.match(GRAMMAR)
        rest = grammar.post_match if grammar
        label = grammar && grammar[:grammar][GRAMMAR_LABEL]&.delete(" ")
        annotations = {
          "origin" => origin && ORIGINS.fetch(origin, origin), "etymology" => squish(etymology),
          "devanagari" => elements(hw, "d"), "equivalent" => equivalents,
          "grammar" => grammar && squish(grammar[:grammar]),
          "pos" => label && POS_NAMES[label], "gender" => label && GENDERS[label],
          "loan_source" => origin && LOANS.key?(origin) ? ORIGINS.fetch(origin) : nil
        }
        sense = rest.split(/\s—\s|:\s—/, 2).first
        Reading.new(headword: elements(hw, "pa").first || strip_tags(hw),
                    romanizations: elements(hw, "i").map { |roman| roman.delete_suffix(",") },
                    annotations: annotations, senses: [[nil, sense]], reflexes: [])
      end
    end
  end
end
