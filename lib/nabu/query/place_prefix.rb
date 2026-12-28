# frozen_string_literal: true

require "sequel"

module Nabu
  module Query
    # The literal head of a --place LIKE pattern as ranges of the place-name
    # index, so a pattern that begins with letters (`oxyrhynch%`) walks the
    # index instead of reading every date-and-place row.
    #
    # The place filter matches case-insensitively (an ILIKE: SQLite's UPPER
    # and LIKE fold the ASCII letters only), while the index orders the
    # names as stored. So the head's first letters are spelled in every
    # case — `oxy`, `Oxy`, `OXY`, `oXy`, … at most MAX_SPELLINGS of them —
    # and each spelling is the range from it up to its successor: every name
    # beginning with it. The ranges are a necessary condition only; the
    # pattern itself still decides, so the answer is the pattern's.
    #
    # A pattern that begins with a wildcard, or carries the escape character
    # in its head, has no head: nil (the rows are read as before).
    module PlacePrefix
      # const: the most case spellings of the head read as ranges (four
      # letters) — a plan bound, not a corpus census.
      MAX_SPELLINGS = 16

      module_function

      # A Sequel condition on +column+ (an OR of ranges), or nil.
      def ranges(column, pattern)
        spellings = spellings(pattern) or return nil

        Sequel.|(*spellings.map { |head| Sequel.&(Sequel.expr(column) >= head, Sequel.expr(column) < successor(head)) })
      end

      # The case spellings of the pattern's literal head, or nil.
      def spellings(pattern)
        head = pattern.to_s[/\A[^%_\\]*/]
        return nil if head.empty?

        variants = [""]
        head.each_char do |char|
          cases = char.match?(/[A-Za-z]/) ? [char.downcase, char.upcase] : [char]
          break if variants.size * cases.size > MAX_SPELLINGS

          variants = variants.flat_map { |prefix| cases.map { |each| prefix + each } }
        end
        variants.first.empty? ? nil : variants
      end

      # The least string greater than every string beginning with +head+:
      # its last character's successor (UTF-8 orders as the code points do).
      def successor(head) = head[0...-1] + (head[-1].ord + 1).chr(Encoding::UTF_8)
    end
  end
end
