# frozen_string_literal: true

require_relative "match_mark"

module Nabu
  module Query
    # The snippet of a lemma hit: a window of the stored (pristine) text
    # around the token that carries the lemma, every surface form of the
    # hit inside the window marked ⟪so⟫ — the plain search's MatchMark. The
    # passage's opening is no snippet for a lemma hit: in a long passage
    # (a Kangyur folio side) the word may stand far from it.
    #
    # The surface forms are the hit's own (the lemma index's pristine
    # ", "-joined list), found in the text as stored; a form a tokenizer
    # closed with punctuation the text does not carry there (ཆོས་ before
    # a shad) is tried without its trailing punctuation. A text where no
    # form is found keeps the old opening window, unmarked.
    module LemmaSnippet
      module_function

      # const: the window's width in characters (the CLI's line width)
      WIDTH = 100
      # const: characters of context kept before the first marked token
      LEAD = 30

      def render(text, surface_forms, width: WIDTH)
        line = text.to_s.tr("\n", " ")
        spans = spans(line, forms(surface_forms))
        return opening(line, width) if spans.empty?

        first = spans.first.first
        start = (first - LEAD).clamp(0, [line.length - width, 0].max)
        stop = [start + width, line.length].min
        inside = spans.select { |from, to| from >= start && to <= stop }
        marked = +""
        cursor = start
        inside.each do |from, to|
          marked << line[cursor...from] << MatchMark.wrap(line[from...to])
          cursor = to
        end
        marked << line[cursor...stop]
        "#{'…' if start.positive?}#{marked}#{'…' if stop < line.length}"
      end

      def opening(line, width)
        line.length > width ? "#{line[0, width]}…" : line
      end

      # The forms to look for, longest first (ཆོས་ཀྱི before ཆོས་), each
      # also without trailing punctuation.
      def forms(surface_forms)
        list = surface_forms.to_s.split(", ").map(&:strip).reject(&:empty?)
        list |= list.map { |form| form.sub(/[\p{P}\s]+\z/, "") }.reject(&:empty?)
        list.sort_by { |form| -form.length }
      end

      # Non-overlapping [from, to) spans of the forms in +line+, in order:
      # whole words first (fert not inside offert); a script written
      # without word breaks (Han) finds none so, and takes the bare
      # occurrences.
      def spans(line, forms)
        whole = scan(line, forms, whole_word: true)
        whole.empty? ? scan(line, forms, whole_word: false) : whole
      end

      def scan(line, forms, whole_word:)
        found = []
        forms.each do |form|
          offset = 0
          while (index = line.index(form, offset))
            stop = index + form.length
            fits = !whole_word || ((!word?(form[0]) || boundary?(line, index - 1)) &&
                                   (!word?(form[-1]) || boundary?(line, stop)))
            found << [index, stop] if fits && found.none? { |from, to| index < to && stop > from }
            offset = index + 1
          end
        end
        found.sort
      end

      # A form's edge that is itself punctuation (the tsheg closing ཆོས་)
      # needs no boundary beyond it.
      def boundary?(line, index)
        index.negative? || index >= line.length || !word?(line[index])
      end

      def word?(char) = char.match?(/[\p{L}\p{M}\p{N}]/)
    end
  end
end
