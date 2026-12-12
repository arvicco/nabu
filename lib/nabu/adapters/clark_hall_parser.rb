# frozen_string_literal: true

require_relative "gutenberg_dictionary_parser"

module Nabu
  module Adapters
    # Clark Hall's Concise Anglo-Saxon Dictionary (2nd ed., 1916) in the
    # Gutenberg HTML edition (ebook 31543) — the gutenberg-html family's
    # Old English reader.
    #
    # == Region and paragraph classes
    #
    # The dictionary runs from the letter-A heading (<a name="letter_A">)
    # to the Gutenberg END marker. The book's ADDITIONS AND CORRECTIONS
    # sit before it and stay outside: the transcribers state "This section
    # is included for completeness. All changes have been made in the
    # text", and the new words it adds are printed again as entries of the
    # body (<p class="addition">) — so the addenda ARE read, once, in
    # place. Inside the region:
    #
    #   <p> with <b class="entry">        one entry (class "addition" when
    #                                     the author's addenda supplied it)
    #   <p class="second">                a numbered sense (II., III.)
    #                                     printed as its own paragraph —
    #                                     continues the entry above
    #   <p class="notation">, "mynote"    transcriber's notes ([[…]] in the
    #                                     plain text) — skipped by rule
    #   <h5 class="letterhead">, <h6>     letter headings, the printer's
    #                                     colophon — skipped
    #   other <p>                         the author's letter notes ("Words
    #                                     beginning with k will be found
    #                                     under c.") — not entries, counted
    #
    # == What one entry yields
    #
    # - entry_id: the transcribers' anchor (word_wyrd) when the entry has
    #   one; the bare cross-reference entries ("āǣlan = onǣlan") carry
    #   none and fall back to the headword.
    # - headword: the bold headword with the book's ge- signs in front —
    #   "+" (always with ge-) and "±" (found with and without it), as
    #   printed: "±wyrd". key_raw adds the strong-verb class superscript
    #   ("ābacan^6"). headword_folded drops the signs, hyphens and
    #   parentheses, then folds (ā→a, æ→ae, ð/þ→th): "wyrd".
    # - gloss: the first italic English (Clark Hall prints the meanings in
    #   italics), trailing punctuation trimmed; nil for pointer entries.
    # - crossrefs: the edition's in-book links, classed by the sign before
    #   them — "=" and "==" (the book's "and its compounds") → equals,
    #   "v." → see, "cf." → cf., anything else (the etymological brackets
    #   "[‘wierd’; weorðan]") → related.
    # - annotations: grammar (the part-of-speech abbreviations printed
    #   after the headword: "f.", "adj."), variants (the vowel and
    #   spelling variants in parentheses after the headword — "(e, eo, i)"
    #   — and a leading comma list: "abbad, abbod, abbot"), ge_prefix
    #   ("+"/"±"), strong_verb_class (the superscript: "6", "1,2"), poetic
    #   ("†" poetry only, "‡" poetry once only), sigla (the source sigla
    #   the entry cites: the small-capital sigla of glossaried texts plus
    #   every capitalized token that is a key of the book's own LIST OF
    #   SIGNS AND ABBREVIATIONS, read from the same file), addition (true
    #   when the paragraph came from the author's addenda).
    #
    # Deliberately coarse (declared): combined sigla ("MtL" = Mt + L,
    # "BJPs") are kept only when the list prints the combination; the NED
    # pointers in quotation marks stay in the body, not as crossrefs (they
    # point into another dictionary the library does not hold).
    class ClarkHallParser < GutenbergDictionaryParser
      LANGUAGE = "ang"
      REGION_FROM = /name="letter_A"/
      REGION_TO = /\*\*\* END OF THE PROJECT GUTENBERG/
      ABBREVIATIONS_FROM = /name="abbrev"/
      ABBREVIATIONS_TO = /name="additions"/

      GRAMMAR = /(?<![\p{L}.])
                 (?:m|f|n|adj|adv|prep|conj|pron|interj|num|pl|sg|indecl|comp|sup|pers
                 |v|anv|art|pres|pret|pp|ptc|subj|imper|inf)
                 \.(?!\p{L})/x
      SIGLUM = /(?<![\p{L}\p{N}])\p{Lu}[\p{L}\p{N}]*/
      LIST_KEY = /(?:\A|\.\s)(\p{Lu}[\p{L}\p{N}]*)\s=\s/
      GE_SIGNS = /[+±]/
      # One printed form: lower-case or hyphen-initial, one word ("eo",
      # "-mæst", "ym(b)") — never a phrase or a queried gender ("m? n?").
      FORM = /\A-?\p{Ll}[\p{L}()-]*-?\z/

      private

      # The keys of the book's LIST OF SIGNS AND ABBREVIATIONS that name
      # sources: capitalized keys printed "KEY = …" (the grammatical and
      # language abbreviations carry a full stop and never match).
      def prepare(path)
        @sigla_keys = Set.new
        GutenbergHtmlBlocks.new(path, from: ABBREVIATIONS_FROM, to: ABBREVIATIONS_TO).each do |node|
          render(node).scan(LIST_KEY) { |(key)| @sigla_keys << key }
        end
      end

      def classify(node)
        return node["class"].to_s.include?("letterhead") ? :letter_heading : :heading unless node.name == "p"

        classes = node["class"].to_s.split
        return :transcriber_note if classes.intersect?(%w[notation mynote])
        return :continuation if classes.include?("second")
        return :entry if node.at_css("b.entry")

        render(node).empty? ? :blank : :author_note
      end

      def anchor_of(node)
        node.at_xpath("./a[starts-with(@name, 'word_')]")&.[]("name")
      end

      def crossref_kind(before)
        case before
        when /=\s*\z/ then "equals"
        when /(?<!\p{L})v\.\s*\z/ then "see"
        when /(?<!\p{L})(?:cf|cp)\.\s*\z/i then "cf."
        else "related"
        end
      end

      def describe(draft)
        node = draft.nodes.first
        bold = node.at_css("b.entry")
        core = flat(bold.xpath("text()|*[not(self::sup)]").map(&:text).join)
        verb_class = bold.at_css("sup")&.text&.then { |sup| flat(sup) }
        signs = bold.xpath("preceding::text()").map(&:text).join.scan(GE_SIGNS).join
        headword = "#{signs}#{core}"
        head = head_segment(bold)
        {
          headword: headword,
          key_raw: verb_class ? "#{headword}^#{verb_class}" : headword,
          folded: fold(core.gsub(/[-()*]/, "")),
          gloss: gloss(node),
          annotations: {
            "grammar" => head.scan(GRAMMAR).uniq.join(" "),
            "variants" => variants(head),
            "ge_prefix" => signs,
            "strong_verb_class" => verb_class,
            "poetic" => head[/[†‡]/],
            "sigla" => sigla(draft, headword),
            "addition" => node["class"].to_s.include?("addition") || nil
          }
        }
      end

      # The text printed between the headword and the first italic, link
      # or "=" — where the variants, the poetic mark and the grammar sit.
      def head_segment(bold)
        top = bold.parent.name == "a" ? bold.parent : bold
        head = +""
        top.xpath("following-sibling::node()").each do |sibling|
          break if sibling.element? && %w[i a].include?(sibling.name)

          text = sibling.text
          if (cut = text.index(/=|\[/))
            head << text[0...cut]
            break
          end
          head << text
        end
        flat(head)
      end

      # "(e, eo, i)" groups whose every part is a lower-case form, and a
      # leading ", abbod, abbot" list; parenthesized sigla ("(Ep, MtL)")
      # are not variants.
      def variants(head)
        forms = []
        if (lead = head[/\A,\s*([^()†‡]+?)(?=\s*(?:\(|[†‡]|#{GRAMMAR}|\z))/o, 1])
          forms.concat(lead.split(/,\s*/).grep(FORM))
        end
        head.scan(/\(([^()]*)\)/) do |(group)|
          parts = group.split(/,\s*/)
          forms.concat(parts) if parts.all? { |part| part.match?(FORM) }
        end
        forms.map(&:strip).reject(&:empty?)
      end

      def gloss(node)
        node.css("i").each do |italic|
          text = flat(italic.text)
          next unless text.match?(/\A[(‘]?\p{Ll}/) && text.scan(/\p{L}/).size >= 3

          return text.sub(/[\s,;:.]+\z/, "")
        end
        nil
      end

      def sigla(draft, headword)
        small = draft.nodes.flat_map { |node| node.css("span.smallcaps").map { |span| flat(span.text) } }
        text = draft.texts.join(" ").delete_prefix(headword)
        listed = text.scan(SIGLUM).select { |token| @sigla_keys.include?(token) }
        (small.grep(/\A\p{Lu}/) + listed).uniq
      end
    end
  end
end
