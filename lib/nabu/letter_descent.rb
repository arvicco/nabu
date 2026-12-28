# frozen_string_literal: true

require_relative "normalize"

module Nabu
  # A letter's descent across scripts as EDGES (child letter ← parent
  # letter), read from what one Translingual character entry of English
  # Wiktionary states — never typed from memory, never a ruling. Two
  # readings, each edge marked with the one that gave it:
  #
  # - "descendants" — the entry's structured Descendants list (wiktextract's
  #   `descendants` tree): each worded node is a child of the nearest
  #   worded node above it, or of the entry itself; the wordless grouping
  #   nodes between them ("Gupta", "Nagari") are kept as +through+.
  # - "prose" — the entry's etymology paragraph, read with a small grammar
  #   of the house phrasings: the FIRST sentence split into clauses at its
  #   top-level commas; a clause that opens with a descent phrase ("From
  #   the Etruscan letter 𐌀 (a)", "derived from the Phoenician letter 𐤀
  #   (ʾ, “aleph”)", "ultimately from …", "itself from …", "Modification
  #   of …", "Modified form of …", "A variation of …", "Inherited from …")
  #   names the parent of the letter the chain stands at, and the chain
  #   moves up to it. A clause that opens otherwise ("closely related to
  #   …", "with a stroke in the middle …", "Latin K or …") states no
  #   descent and is passed over; the chain stays where it was. A hedge
  #   ("Probably", "Possibly", "Perhaps") marks its own clause's edge
  #   uncertain. Later sentences ("Compare …", "Cognates would then …")
  #   are never read.
  #
  # A parent or child is taken only when it is a letter: one encoded
  # character with its combining marks (an Arabic form joined by tatweels
  # counts as its one letter) — "capital A" names A, "the Phoenician
  # character waw (𐤅 (w))" names 𐤅, "the A (𐌀) letter in Old Italic
  # alphabets" names 𐌀, "a variant of omicron (Ο)" names Ο. Anything else
  # (a word, "PS", a pair "Υυ", a conjunct, a reconstruction "*ব") gives no
  # edge.
  module LetterDescent
    Edge = Data.define(:child, :parent, :relation, :uncertain, :basis, :child_label, :parent_label,
                       :parent_roman, :parent_name, :child_roman, :said, :through)

    BASIS_TREE = "descendants"
    BASIS_PROSE = "prose"

    # The hedge words a clause may open with.
    HEDGE = /\A(?<hedge>probably|possibly|perhaps|likely|apparently)\s+/i

    # A clause's descent phrase → the relation the edge records.
    PHRASES = [
      [/\A(?:a\s+)?modified\s+form\s+of\s+/i, "modified from"],
      [/\A(?:a\s+)?modification\s+of\s+/i, "modified from"],
      [/\A(?:a\s+)?variation\s+of\s+/i, "variant of"],
      [/\A(?:a\s+)?variant\s+of\s+/i, "variant of"],
      # "The most common uppercase form is a variant of omicron (Ο)"
      [/\A[^()]*?\bis\s+(?:a\s+)?variant\s+of\s+/i, "variant of"],
      [/\A(?:itself\s+)?derived\s+from\s+/i, "derived from"],
      [/\Ainherited\s+from\s+/i, "inherited from"],
      [/\A(?:a\s+)?(?:late\s+|early\s+)?borrowing\s+from\s+/i, "borrowed from"],
      [/\Aultimately\s+from\s+/i, "ultimately from"],
      [/\A(?:itself\s+)?from\s+/i, "from"]
    ].freeze

    # What may stand between "from" and the parent's description.
    FROM_FORMS = [
      [/\Aa\s+(?:stylistic\s+)?variant\s+of\s+/i, "variant of"],
      [/\Aa\s+modification\s+of\s+/i, "modified from"],
      [/\Aa\s+modified\s+form\s+of\s+/i, "modified from"]
    ].freeze

    # A clause stating kinship, not descent: passed over, the chain stays.
    KINSHIP = /\A(?:(?:closely|distantly)\s+)?(?:related\s+to|cognate\s+(?:with|to)|compare|cf\.)\s/i

    # A letter's name written before its bracketed glyph (lower case, two
    # letters or more), never the word for what it is.
    NAME_WORD = /\A\p{Ll}[\p{Ll}\p{M}ʾʿ'-]+\z/
    KIND_WORD = /\A(?:letter|character|sign|glyph|form|script|alphabet|digraph|ligature)s?\z/i

    LEADING_ARTICLE = /\Athe\s+/i
    QUOTED = /“([^”]+)”/

    module_function

    # The edges +headword+'s etymology paragraph states (basis "prose").
    def prose_edges(headword:, text:)
      sentence = first_sentence(Normalize.nfc(text.to_s.gsub(/\s+/, " ").strip))
      child = headword
      child_label = nil
      child_roman = nil
      edges = []
      top_level_split(sentence, ",").each do |raw|
        clause = raw.strip.sub(/\Aand\s+/i, "")
        hedge = clause[HEDGE, :hedge]
        clause = clause.sub(HEDGE, "") if hedge
        relation, rest = descent_phrase(clause)
        unless relation
          # Kinship is passed over; anything else ends the chain (a later
          # "itself from" would speak of a letter this clause named).
          next if clause.match?(KINSHIP)

          break
        end

        parent = letter_reference(rest) or break
        uncertain = !hedge.nil? || parent[:tail].to_s.match?(/\bor\b/)
        edges << Edge.new(child: child, parent: parent[:glyph], relation: relation, uncertain: uncertain,
                          basis: BASIS_PROSE, child_label: child_label, parent_label: parent[:label],
                          parent_roman: parent[:roman], parent_name: parent[:name], child_roman: child_roman,
                          said: raw.strip, through: [])
        child = parent[:glyph]
        child_label = parent[:label]
        child_roman = parent[:roman]
      end
      edges.reject { |edge| edge.child == edge.parent }
    end

    # The edges +headword+'s Descendants list states (basis "descendants").
    def tree_edges(headword:, descendants:)
      edges = []
      walk = lambda do |nodes, parent, parent_label, through|
        Array(nodes).each do |node|
          next unless node.is_a?(Hash)

          word = Normalize.nfc(node["word"].to_s.strip)
          label = node["lang"].to_s.strip
          if letter?(word)
            tags = (Array(node["tags"]) + Array(node["raw_tags"])).map(&:to_s)
            relation = tags.any? { |tag| tag.match?(/borrow/i) } ? "borrowed" : "descendant"
            roman = node["roman"].to_s.strip
            edges << Edge.new(child: word, parent: parent, relation: relation,
                              uncertain: tags.any? { |tag| tag.strip.casecmp?("uncertain") },
                              basis: BASIS_TREE, child_label: label.empty? ? nil : label,
                              parent_label: parent_label, parent_roman: nil, parent_name: nil,
                              child_roman: roman.empty? ? nil : Normalize.nfc(roman), said: nil, through: through)
            walk.call(node["descendants"], word, label.empty? ? nil : label, [])
          elsif word.empty?
            # A grouping node ("Gupta", "Northern Brahmi"): its children
            # hang from the letter above it, through it.
            walk.call(node["descendants"], parent, parent_label, label.empty? ? through : through + [label])
          end
        end
      end
      walk.call(descendants, headword, nil, [])
      edges.reject { |edge| edge.child == headword }.uniq { |edge| [edge.child, edge.parent] }
    end

    # Is +text+ one letter (see the class note)?
    def letter?(text)
      return false if text.nil? || text.empty? || text.match?(/[\s*]/)
      return false unless text.match?(/\A[\p{L}\p{M}\p{Lm}]+\z/)

      text.gsub(/[\p{M}\u0640]/, "").size == 1
    end

    # The first sentence: up to a full stop at the top level followed by a
    # space and a capital, or the end.
    def first_sentence(text)
      depth = 0
      text.each_char.with_index do |char, index|
        depth += 1 if "(“".include?(char)
        depth -= 1 if ")”".include?(char) && depth.positive?
        next unless char == "." && depth.zero?

        following = text[index + 1, 2].to_s
        return text[0...index] if following.empty? || following.match?(/\A\s\p{Lu}/)
      end
      text.sub(/\.\z/, "")
    end

    # +text+ split at +separator+ where no bracket or quotation is open.
    def top_level_split(text, separator)
      parts = [+""]
      depth = 0
      text.each_char do |char|
        depth += 1 if "(“".include?(char)
        depth -= 1 if ")”".include?(char) && depth.positive?
        if char == separator && depth.zero?
          parts << +""
        else
          parts.last << char
        end
      end
      parts.map(&:strip).reject(&:empty?)
    end

    # [relation, the rest of the clause] for a clause that opens with a
    # descent phrase; nil otherwise.
    def descent_phrase(clause)
      PHRASES.each do |pattern, relation|
        next unless clause.match?(pattern)

        rest = clause.sub(pattern, "")
        if relation == "from"
          FROM_FORMS.each do |form, named|
            next unless rest.match?(form)

            return [named, rest.sub(form, "")]
          end
        end
        return [relation, rest]
      end
      nil
    end

    # The letter a clause names, with how the clause names it:
    # { glyph:, label:, roman:, name: } or nil.
    def letter_reference(rest)
      rest = rest.sub(LEADING_ARTICLE, "").sub(/\Asome\s+[^(]*?\s+of\s+/i, "")
      head, paren, tail = head_and_paren(rest)
      words = head.split
      last = words.last
      inner = paren && top_level_split(paren, ",")
      inner_first = inner && inner.first.to_s.split.first
      # A letter in brackets is taken only when it is no romanization:
      # "the Gupta letter (ā)" names a letter Unicode does not encode.
      bracketed = inner_first if inner_first && letter?(inner_first) && !inner_first.match?(/\p{Latin}/)
      # The letter among the words: the first that is no plain ASCII
      # ("From Ω curved upward"), else the last word when it is one
      # ("capital A") and no letter of another script stands in brackets.
      at = words.index { |word| letter?(word) && !word.ascii_only? }
      at ||= words.size - 1 if last && letter?(last) && !bracketed
      glyph = if at
                words[at]
              elsif bracketed
                inner = [inner.first.split.drop(1).join(" ")] + inner.drop(1)
                bracketed
              end
      return nil unless glyph

      words = words.first(at) if at
      fields = paren_fields(inner)
      # A letter in brackets after its name: "omicron (Ο)", "the Phoenician
      # character waw (𐤅 (w))".
      if !at && fields[:name].nil? && words.last&.match?(NAME_WORD) && !words.last.match?(KIND_WORD)
        fields[:name] = words.pop
      end
      label = words.join(" ").strip
      label = nil if label.empty?
      { glyph: glyph, label: label, tail: tail, **fields }
    end

    # The text before the first top-level bracket, the bracket's content
    # and what follows it.
    def head_and_paren(text)
      start = text.index("(") or return [text.strip, nil, nil]
      depth = 0
      text.each_char.with_index do |char, index|
        next if index < start

        depth += 1 if char == "("
        depth -= 1 if char == ")"
        return [text[0...start].strip, text[(start + 1)...index].strip, text[(index + 1)..].strip] if depth.zero?
      end
      [text[0...start].strip, text[(start + 1)..].strip, nil]
    end

    # The romanization (the unquoted parts) and the letter's name (the
    # quoted part) a bracket gives: "ʾ, “aleph”" → roman ʾ, name aleph.
    def paren_fields(inner)
      return { roman: nil, name: nil } if inner.nil?

      parts = inner.map(&:strip).reject(&:empty?)
      name = parts.filter_map { |part| part[QUOTED, 1] }.first
      roman = parts.grep_v(QUOTED).map { |part| part.delete("()").strip }.reject(&:empty?)
      { roman: roman.empty? ? nil : roman.join(", "), name: name }
    end
  end
end
