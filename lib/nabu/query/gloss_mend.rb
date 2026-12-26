# frozen_string_literal: true

module Nabu
  module Query
    # The read-side mend of a dictionary gloss laid cut inside the entry's
    # leading grammatical note: "(rarely n. g. ardharcā̂di; the older form of
    # the" for Monier-Williams' 1. dharma, where the parser stopped at a
    # citation inside the note. Such a gloss opens a parenthesis it never
    # closes, and it is not a meaning. The mend reads the entry's stored
    # body: it finds the cut note there, skips the whole note, and takes the
    # rest of that line (the first sense), cut on a word boundary. When the
    # body cannot mend it the gloss is nil, so the next ranked entry speaks
    # instead. A gloss that is not a cut note passes through untouched.
    module GlossMend
      # const: the display length of a mended gloss, cut at a word boundary — a UX bound, not a corpus claim
      CAP = 240

      def self.cut_note?(gloss)
        text = gloss.to_s
        text.start_with?("(") && text.count("(") > text.count(")")
      end

      # The gloss to show: +gloss+ itself, the first sense read from +body+
      # after the note, or nil.
      def self.mend(gloss, body)
        return gloss unless cut_note?(gloss)

        flat = body.to_s.gsub(/[ \t]+/, " ")
        # A gloss stored capped ends in an ellipsis the body does not carry.
        needle = gloss.to_s.gsub(/\s+/, " ").sub(/\s*…\z/, "")
        start = flat.index(needle)
        return nil if start.nil?

        rest = after_group(flat[start..])
        return nil if rest.nil?

        sense = rest.lines.first.to_s.sub(/\A[\s,.;:]+/, "").strip
        sense = drop_unclosed_tail(sense).sub(/[\s,;:.(\[]+\z/, "")
        sense = whole_group(flat[start, flat.length - start - rest.length], needle) if sense.empty?
        sense = cap(sense.to_s)
        sense.empty? ? nil : sense
      end

      # const: the most a stored gloss may lack of its closed group and still be that group — a stop and the close
      LOST_CLOSE = 3

      # The closed group itself when the stored gloss is that group short
      # only of its close ("(皆憂也" for "(皆憂也。)", the TSJ definition):
      # nothing follows it, and it is the definition, not a note.
      def self.whole_group(group, needle)
        group.length - needle.length <= LOST_CLOSE ? group : nil
      end
      private_class_method :whole_group

      # +rows+ (Hashes carrying :gloss and the dictionary_entries row id
      # under +id_key+) with every cut gloss mended from its entry's body —
      # the one read every surface printing a gloss shares; only the cut
      # rows' bodies are fetched.
      def self.rows(catalog, rows, id_key:)
        cut = rows.select { |row| cut_note?(row[:gloss]) }
        return rows if cut.empty?

        bodies = catalog[:dictionary_entries].where(id: cut.map { |row| row.fetch(id_key) }).select_hash(:id, :body)
        rows.map do |row|
          cut_note?(row[:gloss]) ? row.merge(gloss: mend(row[:gloss], bodies[row.fetch(id_key)])) : row
        end
      end

      # The text after the balanced "(…)" group +text+ opens with; nil when
      # the group never closes.
      def self.after_group(text)
        depth = 0
        text.each_char.with_index do |char, index|
          depth += 1 if char == "("
          depth -= 1 if char == ")"
          return text[(index + 1)..] if depth.zero?
        end
        nil
      end
      private_class_method :after_group

      def self.drop_unclosed_tail(text)
        text = text[0...text.rindex("(")] while text.count("(") > text.count(")") && text.rindex("(")
        text
      end
      private_class_method :drop_unclosed_tail

      def self.cap(text)
        return text if text.length <= CAP

        "#{text[0, CAP].sub(/\s+\S*\z/, '')} …"
      end
      private_class_method :cap
    end
  end
end
