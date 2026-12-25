# frozen_string_literal: true

require_relative "proofread_index_dictionary"

module Nabu
  module Adapters
    # Jehan Lagadeuc's Catholicon (Tréguier: Jehan Calvez, 1499) — the
    # Breton–French–Latin dictionary compiled in 1464 and printed in 1499,
    # the first dictionary of Breton and of French, and the largest body of
    # Middle Breton vocabulary — in R.-F. Le Men's edition (Lorient 1867,
    # "Documents pour servir à l'étude de l'histoire et de la langue
    # bretonnes"), transcribed on French Wikisource from the scan
    # "Livre:Lagadeuc - Catholicon, 1867.djvu" (the main-namespace page
    # "Catholicon (Lagadec)/1867" transcludes scan pages 7–254).
    #
    # == The census (2026-12-24, read first-hand on the API)
    #
    # The Index lists 270 pages. BODY is scan pages 23–247 (printed pages
    # 1–225): the Latin prologue (23–25) and the dictionary, "A" opening on
    # 26. Outside it (skipped by rule, never read): 1–22 (covers, Le Men's
    # title, the printer's mark note, his introduction, the incipit page,
    # a blank) and 248–270 (the colophon of 1499, the closing verses, the
    # errata, blanks). Proofreading levels across the 225 body pages:
    # 11 validated · 65 proofread · 149 NOT proofread (the OCR layer,
    # visibly faulty: "couceder", "concludcre") · 0 without text. Every
    # level that holds text is read (the base's floor): 225 pages, 3 of
    # them the prologue, starting no entry; the 149 not-proofread pages'
    # entries carry text_nature "not-proofread", which the define card
    # prints.
    #
    # == Entry shape
    #
    # Each entry is one paragraph opening on its Breton head in small
    # capitals ({{sc|Bleiz}}, ''g''. loup. ''l''. lupus.). headword = the
    # first small-caps word group, an editor's parenthetical query dropped
    # ("Abaisset (Abaffet ?)" → "Abaisset"); key_raw = the whole head up to
    # its first comma or semicolon ("Blam pe bezaff blamet"); gloss = the
    # first French gloss (after ''g''.); annotations latin = the first
    # Latin equivalent (after ''l''.); body = the paragraph as plain text.
    # entry_id = "<scan page>:<headword>", a homograph on the same page
    # numbered ("…:Bleiz-2"). Letter headings ({{c|''A.''}}) and the
    # incipit rubric are not entries. Sub-entries (''Item'' …, ''b''. …)
    # and the ''uide in'' pointers stay in the body — the print marks them
    # in italics only, never as links.
    #
    # == License
    #
    # The 1499 text and Le Men's 1867 edition are public domain; the
    # transcription layer is the site's: "Le texte est disponible sous
    # licence Creative Commons Attribution-partage dans les mêmes
    # conditions ; d'autres conditions peuvent s'appliquer." (the
    # fr.wikisource.org footer, verbatim, read 2026-12-24) — CC BY-SA →
    # attribution, credit the Wikisource contributors.
    class FrWikisourceCatholicon < ProofreadIndexDictionary
      API_URL = "https://fr.wikisource.org/w/api.php"
      INDEX_TITLE = "Livre:Lagadeuc - Catholicon, 1867.djvu"
      BODY = (23..247)
      STATE_FILE = ".fr-wikisource-catholicon-fetch.json"
      DICTIONARY_SLUG = "fr-wikisource-catholicon"
      LANGUAGE = "xbm"
      TITLE = "Lagadeuc, Catholicon (Tréguier 1499), ed. Le Men (Lorient 1867) — Middle Breton–French–Latin"

      MANIFEST = Nabu::SourceManifest.new(
        id: "fr-wikisource-catholicon",
        name: "French Wikisource — Lagadeuc's Catholicon (1499), Le Men's edition (1867)",
        license: "The 1499 text and the 1867 edition are public domain; the transcription layer: " \
                 "\"Le texte est disponible sous licence Creative Commons Attribution-partage dans les mêmes " \
                 "conditions ; d'autres conditions peuvent s'appliquer.\" (fr.wikisource.org footer, verbatim, " \
                 "read 2026-12-24) — Creative Commons Attribution-ShareAlike → attribution, credit the " \
                 "Wikisource contributors",
        license_class: "attribution",
        upstream_url: "https://fr.wikisource.org/wiki/Livre:Lagadeuc_-_Catholicon,_1867.djvu",
        parser_family: "wikisource-proofread",
        credit: "French Wikisource (fr.wikisource.org) contributors, CC BY-SA — Jehan Lagadeuc, Catholicon " \
                "(1499), ed. R.-F. Le Men (1867)"
      )

      SMALL_CAPS = /\A\{\{sc\|([^{}]*)\}\}/
      HEADING = /\A\{\{(?!sc\||tiret2\|)/
      FRENCH = /''g''[.,]\s*(.*?)(?=''|\z)/m
      LATIN = /''l''[.,]\s*(.*?)(?=''|;|\s—|\z)/m

      private

      # Paragraphs: one opening on a small-caps head starts an entry; a
      # paragraph opening on another template is a heading or rubric; any
      # other paragraph continues — the page's fragment before the first
      # entry, the current entry after it.
      def split_page(body)
        fragment = []
        items = []
        body.split(/\n[ \t]*\n/).map(&:strip).reject(&:empty?).each do |paragraph|
          if paragraph.match?(SMALL_CAPS)
            items << paragraph
          elsif paragraph.match?(HEADING)
            next
          elsif items.empty?
            fragment << paragraph
          else
            items[-1] = "#{items[-1]}\n#{paragraph}"
          end
        end
        PageSplit.new(fragment: fragment.empty? ? nil : fragment.join("\n"), items: items)
      end

      def build_entry(item, page:, annotations:, seen:)
        head = self.class.clean(item[SMALL_CAPS, 1])
        headword = head.sub(/\s*\([^()]*\)\s*\z/, "")
        headword = head if headword.empty?
        seen[headword] += 1
        latin = first_gloss(item, LATIN)
        Nabu::DictionaryEntry.new(
          entry_id: seen[headword] > 1 ? "#{page}:#{headword}-#{seen[headword]}" : "#{page}:#{headword}",
          key_raw: self.class.clean(item.split(/,|\s;/, 2).first), language: LANGUAGE,
          headword: Normalize.nfc(headword),
          headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: first_gloss(item, FRENCH), body: Normalize.nfc(self.class.clean(item)),
          annotations: annotations.merge("latin" => latin).compact
        )
      end

      def first_gloss(item, pattern)
        raw = item[pattern, 1] or return nil
        text = self.class.clean(raw).sub(/[\s,;.:—-]+\z/, "")
        text.empty? ? nil : Normalize.nfc(text)
      end

      # The running head ({{nr||— 28 —|}}, {{c|— 4 —}}) in the page header.
      def printed_page(wikitext) = wikitext[%r{\A<noinclude>.*?</noinclude>}m].to_s[/—\s*(\d+)\s*—/, 1]
    end
  end
end
