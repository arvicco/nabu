# frozen_string_literal: true

require_relative "proofread_index_dictionary"

module Nabu
  module Adapters
    # Alexander MacBain, An Etymological Dictionary of the Gaelic Language
    # (2nd ed., Stirling: Eneas Mackay, 1911; MacBain †1907) — the first
    # historical dictionary of Scottish Gaelic: each headword with its
    # meaning and its etymology through Irish, Old Irish, Welsh, Breton and
    # the reconstructed Celtic forms to the Indo-European comparanda.
    # Transcribed on English Wikisource from the scan "Index:Alexander
    # Macbain - An Etymological Dictionary of the Gaelic Language.djvu"; the
    # work's 30 main-namespace pages (the letters A–U and the front and back
    # matter) transclude it.
    #
    # == The census (2026-12-24, read first-hand on the API)
    #
    # The Index lists 494 pages. BODY is scan pages 69–460 (printed pages
    # 1–392): the dictionary A–U (69–458, as the letter pages transclude
    # it) and the "Supplementary words not given in the body of the
    # dictionary" (459–460). Outside it (skipped by rule, never read):
    # 1–68 (covers, prefaces, abbreviations, authors quoted, the Outlines of
    # Gaelic Etymology and its supplement — running prose, not entries) and
    # 461–494 (the national, personal and surname lists, blanks).
    # Proofreading levels across the 392 body pages: 4 validated · 139
    # proofread · 249 NOT proofread · 0 without text; every level that
    # holds text is read (the base's floor), the 249 not-proofread pages'
    # entries marked text_nature "not-proofread" on the define card.
    #
    # == Entry shape
    #
    # Every entry is marked up: {{anchor|<id>}} then {{outdent|'''head''',
    # meaning, etymology…}}; an entry broken by a page ends {{outdent/s}}…
    # on one page and resumes before the first anchor of the next.
    # entry_id = upstream's anchor id ("a2", "abhainn(1)") — the
    # supplementary words keyed "supplement:<id>" apart from the body;
    # key_raw = the anchor's parameters verbatim; headword = the first bold
    # word; gloss = the meaning before the first etymological statement
    # (best-effort: cut at the first ";", ":", italic form or language
    # abbreviation); body = the whole entry as plain text — the etymology
    # IS the body. The cross-reference links ([[…/B#bog|bog]]) keep their
    # label in the body. Letter headings and the title block are not text.
    #
    # == License
    #
    # The 1911 book is public domain; the transcription layer is the
    # site's: "Text is available under the Creative Commons
    # Attribution-ShareAlike License; additional terms may apply." (the
    # en.wikisource.org footer, verbatim, read 2026-12-24) → attribution,
    # credit the Wikisource contributors.
    class EnWikisourceMacbain < ProofreadIndexDictionary
      API_URL = "https://en.wikisource.org/w/api.php"
      INDEX_TITLE = "Index:Alexander Macbain - An Etymological Dictionary of the Gaelic Language.djvu"
      BODY = (69..460)
      SUPPLEMENT = (459..460)
      STATE_FILE = ".en-wikisource-macbain-fetch.json"
      DICTIONARY_SLUG = "en-wikisource-macbain"
      LANGUAGE = "gla"
      TITLE = "MacBain, An Etymological Dictionary of the Gaelic Language (2nd ed., Stirling 1911)"

      MANIFEST = Nabu::SourceManifest.new(
        id: "en-wikisource-macbain",
        name: "English Wikisource — MacBain's Etymological Dictionary of the Gaelic Language (1911)",
        license: "The 1911 book is public domain (A. MacBain †1907); the transcription layer: \"Text is " \
                 "available under the Creative Commons Attribution-ShareAlike License; additional terms may " \
                 "apply.\" (en.wikisource.org footer, verbatim, read 2026-12-24) → attribution, credit the " \
                 "Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://en.wikisource.org/wiki/An_Etymological_Dictionary_of_the_Gaelic_Language",
        parser_family: "wikisource-proofread",
        credit: "English Wikisource (en.wikisource.org) contributors, CC BY-SA — Alexander MacBain, An " \
                "Etymological Dictionary of the Gaelic Language (1911)"
      )

      ANCHOR = /\{\{anchor\|([^{}]*)\}\}/
      HEADING_LINE = /^[ \t]*\{\{(?:c|rule|center)\b.*$/
      BOLD = /'''(.+?)'''(?!')(.*)/m # "'''a''''" is the head a'
      # Where the meaning ends and the etymology begins.
      ETYMOLOGY_START = /\A(?:[[:upper:]][[:alpha:]'’]*\.|so\b|from\b|cf\.|see\b|as in\b|Celtic\b|Norse\b|Pre-)/

      private

      def split_page(body)
        text = body.gsub(%r{<section\s[^>]*/>}, "").gsub(HEADING_LINE, "")
        pieces = text.split(ANCHOR, -1)
        fragment = pieces.shift.to_s.strip
        items = pieces.each_slice(2).map { |anchor, entry| "{{anchor|#{anchor}}}#{entry}" }
        PageSplit.new(fragment: fragment.empty? ? nil : fragment, items: items)
      end

      def build_entry(item, page:, annotations:, seen:)
        anchor = item[ANCHOR, 1]
        text = item.sub(ANCHOR, "")
        id = anchor.split("|").first.strip
        id = "supplement:#{id}" if SUPPLEMENT.cover?(page)
        seen[id] += 1
        id = "#{id}@#{page}-#{seen[id]}" if seen[id] > 1
        quoted = self.class.clean(text, keep_quotes: true)
        bold = quoted.match(BOLD) or return nil
        headword = Normalize.nfc(unquote(bold[1]))
        body = Normalize.nfc(unquote(quoted))
        return nil if headword.empty? || body.empty?

        extra = SUPPLEMENT.cover?(page) ? { "section" => "supplementary words" } : {}
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: anchor, language: LANGUAGE, headword: headword,
          headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: meaning(bold[2]), body: body, annotations: annotations.merge(extra)
        )
      end

      # The meaning: the text after the head (and any variant heads) up to the first ";", ":" or
      # italic form, then the comma-pieces before the first etymological
      # statement.
      def meaning(rest)
        # variant heads printed beside the first ('''dìoghail''', '''dìol''', avenge)
        span = rest.sub(/\A(?:[\s,]*'''[^']+''')+/, "").sub(/\A[\s,]+/, "")
        return nil if span.start_with?("=")

        span = first_sentence(span.split(/;|:|''/, 2).first.to_s)
        pieces = span.split(/,\s*/).take_while { |piece| !piece.strip.match?(ETYMOLOGY_START) }
        gloss = pieces.join(", ").strip.sub(/[\s,.(]+\z/, "")
        gloss.empty? ? nil : Normalize.nfc(gloss)
      end

      # Up to the first ". " before a capital outside parentheses ("who,
      # that (rel. pron.). In G. this…" → "who, that (rel. pron.)").
      def first_sentence(span)
        depth = 0
        span.each_char.with_index do |char, index|
          depth += 1 if char == "("
          depth -= 1 if char == ")" && depth.positive?
          next unless char == "." && depth.zero? && span[(index + 1)..].match?(/\A\s+[[:upper:]]/)

          return span[0..index]
        end
        span
      end

      def unquote(text) = text.gsub(/'{2,}/, "").gsub(/[[:space:]]+/, " ").strip

      # The running head: {{rh|56|…|}} or {{rh||…|135}}.
      def printed_page(wikitext)
        head = wikitext[%r{\A<noinclude>.*?</noinclude>}m].to_s
        found = head.match(/\{\{rh\|(\d*)\|.*\|(\d*)\}\}/m) or return nil
        [found[1], found[2]].find { |number| !number.empty? }
      end
    end
  end
end
