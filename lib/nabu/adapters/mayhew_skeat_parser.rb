# frozen_string_literal: true

require_relative "gutenberg_dictionary_parser"

module Nabu
  module Adapters
    # Mayhew & Skeat's Concise Dictionary of Middle English (1888) in the
    # Gutenberg HTML edition (ebook 10625) — the gutenberg-html family's
    # Middle English reader.
    #
    # == Region and paragraph classes
    #
    # The dictionary runs from the letter-A heading (<a name = "letter_A">)
    # to the ADDITIONS AND CORRECTIONS chapter (<a name="chap04">), which
    # stays outside: the transcribers state "This section is included for
    # completeness. All changes have been made in the text. … additions
    # are shown as outlined paragraphs" — every added article is printed
    # again in the body as <p class="addition"> and every added note as
    # <p class="addition notation">, so the addenda ARE read, once, in
    # place. Inside the region:
    #
    #   <p> with <b class="entry">       one entry (class "addition" when
    #                                    the authors' addenda supplied it)
    #   <p class="notation">,            the authors' notes under an
    #   "addition notation"              article ("Note that many of the
    #                                    above forms …") — continue it
    #   <p class="mynote">, "center      transcriber's notes — skipped by
    #   smaller"                         rule
    #   <h2>, <h5>                       letter headings and the authors'
    #                                    letter notes ("X is written in some
    #                                    MSS. for sh") — not entries, counted
    #
    # == What one entry yields
    #
    # - entry_id: the transcribers' anchor (word_abasshen; homographs are
    #   told apart there by part of speech and number, word_a_prefix_9).
    # - headword: the bold headword as printed ("A-bac", "Abasshen",
    #   "Maydenhod(e)"); headword_folded drops a parenthesized optional
    #   ending and hyphens, then folds: "maydenhod".
    # - gloss: the English after the part of speech, up to the first
    #   siglum, ";" or the etymology dash ("to abash"); nil for pointer
    #   articles ("Abeah, Abeh; see Abuȝen.").
    # - crossrefs: the edition's in-book links, classed by the word before
    #   them — "see"/"See also" → see, "cf."/"cp." → cf., "=" → equals,
    #   anything else (the prefix pointers "(A- 9.)") → related.
    # - annotations: grammar (the italic part of speech: "v.", "sb.",
    #   "pp. adj."), forms (the bold attested spellings the article lists:
    #   "abasshed", "abaist"), etymology (the note after the dash: "OF.
    #   esbahiss- stem of …"), sigla (every token of the entry that is a
    #   key of the book's own Clarendon Press glossaries and FULL LIST OF
    #   AUTHORITIES, read from the same file: "S3", "C2", "PP", "Cotg."),
    #   addition (true when the authors' addenda supplied the article).
    class MayhewSkeatParser < GutenbergDictionaryParser
      LANGUAGE = "enm"
      REGION_FROM = /name = "letter_A"/
      REGION_TO = /name="chap04"/
      AUTHORITIES_FROM = /name = "glossaries"/
      AUTHORITIES_TO = /name = "languages"/

      # "Cotg.: Cotgrave …" keeps its full stop; "S2.—Specimens …" does not
      # (there the stop closes the siglum before the dash).
      AUTHORITY_KEY = /\A(?:\d+\*?\.\s*)?(\p{Lu}[^:—\s]{0,12}?)(?::|\.?—)/
      SIGLUM = /(?<![\p{L}\p{N}])\p{Lu}[\p{L}\p{N}]*\.?/
      GRAMMAR_GLUE = /\A[\s,]*(?:and|or|&)?[\s,]*\z/

      private

      def prepare(path)
        @sigla = {}
        GutenbergHtmlBlocks.new(path, from: AUTHORITIES_FROM, to: AUTHORITIES_TO).each do |node|
          text = render(node)
          next unless node.name == "p" && (node["class"] == "title" || text.match?(/\A\d+\*?\./))

          key = text[AUTHORITY_KEY, 1] or next
          [key, "#{key}.", key.delete_suffix(".")].each { |form| @sigla[form] ||= key }
        end
      end

      def classify(node)
        return node.name == "h2" ? :letter_heading : :letter_note unless node.name == "p"

        classes = node["class"].to_s.split
        return :transcriber_note if classes.intersect?(%w[mynote center smaller])
        return :continuation if classes.include?("notation")
        return :entry if node.at_css("b.entry")

        render(node).empty? ? :blank : :author_note
      end

      def anchor_of(node)
        node.at_xpath(".//a[starts-with(@name, 'word_')]")&.[]("name")
      end

      def crossref_kind(before)
        case before
        when /(?<!\p{L})see(?: also)?\s*\z/i then "see"
        when /(?<!\p{L})c[fp]\.\s*\z/i then "cf."
        when /=\s*\z/ then "equals"
        else "related"
        end
      end

      def describe(draft)
        node = draft.nodes.first
        bold = node.at_css("b.entry")
        # Six headwords print an optional ending as a second bold inside
        # the anchor ("Maydenhod(e)"): the anchor's text is the headword.
        headword = flat((bold.parent.name == "a" ? bold.parent : bold).text)
        grammar, after = grammar_run(bold)
        text = draft.texts.first
        {
          headword: headword, key_raw: headword,
          folded: fold(headword.gsub(/\([^()]*\)/, "").delete("-")),
          gloss: grammar && gloss(after),
          annotations: {
            "grammar" => grammar,
            "forms" => forms(node),
            "etymology" => text.split("—", 2)[1]&.strip,
            "sigla" => sigla(draft, headword),
            "addition" => node["class"].to_s.split.include?("addition") || nil
          }
        }
      end

      # The italic part of speech right after the headword ("<i>v.</i>",
      # "<i>pp.</i> and <i>adj.</i>") and the text that follows it.
      def grammar_run(bold)
        top = bold.ancestors("a").first || bold
        labels = []
        rest = +""
        top.xpath("following-sibling::node()").each do |sibling|
          if rest.empty? && sibling.element? && sibling.name == "i"
            labels << flat(sibling.text)
          elsif rest.empty? && sibling.text? && sibling.text.match?(GRAMMAR_GLUE)
            next
          else
            rest << (sibling.element? ? render(sibling) : sibling.text)
          end
        end
        labels.empty? ? [nil, nil] : [labels.join(" "), flat(rest)]
      end

      # The English up to the etymology dash, the first ";" and the first
      # ", <siglum>".
      def gloss(after)
        text = after[/\A[^—;]*/]
        siglum = text.to_enum(:scan, /,\s*(#{SIGLUM})/o).map { Regexp.last_match }
        siglum = siglum.find { |match| @sigla.key?(match[1]) }
        text = text[0...siglum.begin(0)] if siglum
        text = text.split(/\.\s+(?=\p{Lu})/, 2).first.to_s
        text = text.sub(/\A\(\d+\)/, "").sub(/\A[\s,]+/, "").sub(/[\s,;:.]+\z/, "")
        text.scan(/\p{L}/).empty? ? nil : text
      end

      def sigla(draft, headword)
        draft.texts.join(" ").delete_prefix(headword).scan(SIGLUM).filter_map { |token| @sigla[token] }.uniq
      end

      # The bold attested spellings before the etymology dash; the bold
      # capitalized words there are references to other articles, not forms.
      def forms(node)
        bolds = node.css("b").reject { |b| b["class"] == "entry" || b.ancestors("a[href]").any? }
        bolds = bolds.reject { |b| b.xpath("preceding::text()").map(&:text).join.include?("—") }
        bolds.map { |b| flat(b.text).sub(/[\s,;:.]+\z/, "") }.grep(/\A\p{Ll}/).uniq
      end
    end
  end
end
