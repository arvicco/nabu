# frozen_string_literal: true

require_relative "gutenberg_dictionary_parser"

module Nabu
  module Adapters
    # Lübben & Walther's Mittelniederdeutsches Handwörterbuch (Norden and
    # Leipzig, 1888) in the Gutenberg HTML edition (ebook 61948) — the
    # gutenberg-html family's Middle Low German reader.
    #
    # == Region and paragraphs
    #
    # The dictionary runs from the letter-A heading (<h2>A</h2>) to the
    # transcribers' notes (<div class="tnote">, a list of the misprints
    # they corrected in the text — outside the region). The book has no
    # separate addenda: its "Nachtrag" remarks sit inside the articles
    # ("=vure,= … Nachtrag: das Subst. bed. auch Frohnfuhre") and are read
    # with them. The edition has no anchors or links. Inside the region:
    #
    #   <p> opening with the bold headword    one entry
    #   <p> opening "(" with no bold          the authors' letter notes
    #                                         ("(v steht gegen Ausgang des
    #                                         Mittelalters auch bisweilen
    #                                         für w.)") — not entries, counted
    #   <h2>                                  letter headings, counted
    #
    # Ten compounds print a bracketed first element before the bold
    # ("(ambachts)-, amptsbêr,") and two paragraphs lost part of the bold
    # in transcription ("b<b>alch-penninge,</b>", an unbolded
    # "grôtmodigen,"): the head is everything before the first italic, the
    # bold included, so all twelve are entries.
    #
    # == What one entry yields
    #
    # - entry_id: the headword, numbered 1-based in file order when it is
    #   printed more than once ("acht:1" … "acht:3") — the edition carries
    #   no ids.
    # - headword: the first form of the bold head that is not a bound
    #   element (the comma list "abbadisse, -dische, abdisse" → abbadisse;
    #   "(ambachts)-, amptsbêr" and "(bak-), backisern" → the second form;
    #   a head that is only a bound element, "ane-", keeps it); a trailing "(…)"
    #   alternative moves to the variants. headword_folded keeps the
    #   letters of a LEADING bracket (the compound's alternative first
    #   element: "adel-, (addel)pôl" → "addelpol"), drops any other
    #   bracket with its content ("acht(-, ach-, ac)bar" → "achtbar"),
    #   hyphens and "?", then folds (â→a, ô→o).
    # - gloss: the first italic German after the part of speech, up to
    #   the first ";" or sense number ("f. 1. Acht, Aufmerksamkeit,
    #   Sorgfalt. 2. Art u. Weise" → "Acht, Aufmerksamkeit, Sorgfalt").
    # - crossrefs: a head followed by "= other" (the book's pointer
    #   articles: "wûste = wôste") → one equals pointer, resolved by the
    #   folded target.
    # - annotations: grammar (the leading part-of-speech abbreviations of
    #   the first italic: "f.", "sw. v.", "st. sw. f."), variants (the
    #   other forms of the bold head: "-dische", "abdisse").
    #
    # Deliberately unmined (declared): the "s. vrochte" pointers inside the
    # italic glosses, the run-on compounds the articles print in bold
    # ("=acht, achte,= … =achtbrêf,= Schreiben …" — they stay in the
    # body of the article that prints them), and the Latin and source
    # words in the bodies (the book cites no sigla list).
    class LuebbenWaltherParser < GutenbergDictionaryParser
      LANGUAGE = "gml"
      REGION_FROM = %r{<h2>A</h2>}
      REGION_TO = /class="tnote"/

      GRAMMAR = /\A(?:(?:st|sw|f|m|n|v|adj|adv|präp|conj|interj|pron|num|part|pl|sg|subst|comp|superl
                       |refl|trans|intr|intrans|unpers|abs)\.\??,?\s*(?:u\.\s+)?)+/x
      # A bound first element printed before the headword: "ampts-",
      # "(ambachts)-", "(bak-)".
      BOUND = /-\)?\z|\A\([^()]*\)\z/
      POINTER = /\A\s*=\s*(\p{L}[\p{L}\- ]*?)\s*(?=[.,;:?()\d]|\z)/

      private

      def classify(node)
        return :letter_heading unless node.name == "p"
        return :letter_note if node.at_css("b").nil? && render(node).start_with?("(")

        render(node).empty? ? :blank : :entry
      end

      def describe(draft)
        node = draft.nodes.first
        head, = split_head(node)
        parts = depth_zero_split(head.sub(/[\s,:]+\z/, ""))
        main = parts.find { |part| !part.match?(BOUND) } || parts.first
        variants = parts - [main]
        if (alt = main[/\s+\(([^()]+)\)\z/, 1])
          main = main.sub(/\s+\([^()]+\)\z/, "")
          variants.unshift(alt)
        end
        grammar, gloss = italic_gloss(node)
        {
          headword: main, key_raw: head.sub(/[\s,:]+\z/, ""),
          folded: present(fold(fold_form(main))) || fold(main.delete("()-?")),
          gloss: gloss,
          annotations: { "grammar" => grammar, "variants" => variants }
        }
      end

      def fold_form(form)
        form.sub(/\A\(([^()]*)\)/, '\\1').gsub(/\([^()]*\)/, "").delete("-?")
      end

      def text_crossrefs(draft)
        _, rest = split_head(draft.nodes.first)
        target = rest[POINTER, 1]&.strip
        return [] if target.nil? || target.empty?

        [Nabu::DictionaryCrossref.new(kind: "equals", label: "= #{target}", target: target,
                                      target_folded: present(fold(target.delete("-?"))))]
      end

      # The head (everything before the first italic, closing with the
      # first bold) and the text after it; an unbolded head ends at its
      # first comma.
      def split_head(node)
        head = +""
        rest = +""
        open = true
        node.children.each do |child|
          open = false if child.element? && child.name == "i"
          (open ? head : rest) << (child.element? ? render(child) : child.text)
          open = false if child.element? && child.name == "b"
        end
        head = flat(head)
        if node.at_css("b").nil? && (cut = head.index(","))
          rest = "#{head[(cut + 1)..]} #{rest}"
          head = head[0..cut]
        end
        [head, flat(rest)]
      end

      def depth_zero_split(text)
        parts = [+""]
        depth = 0
        text.each_char do |char|
          depth += 1 if char == "("
          depth -= 1 if char == ")" && depth.positive?
          if char == "," && depth.zero?
            parts << +""
          else
            parts.last << char
          end
        end
        parts.map(&:strip).reject(&:empty?)
      end

      def italic_gloss(node)
        italic = node.at_css("i") or return [nil, nil]
        text = render(italic)
        grammar = text[GRAMMAR]&.strip
        rest = text.delete_prefix(text[GRAMMAR].to_s)
        rest = rest.sub(/\A1\.\s*/, "").split(/;|\.\s+\d+\.\s|\s–\s/, 2).first.to_s.sub(/[\s,;:.]+\z/, "")
        [present(grammar), rest.scan(/\p{L}/).size >= 2 ? rest : nil]
      end
    end
  end
end
