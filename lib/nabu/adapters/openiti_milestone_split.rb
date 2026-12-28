# frozen_string_literal: true

module Nabu
  module Adapters
    # The openiti rule for a unit that runs over a whole book: it is cited
    # milestone by milestone. A unit is one "# " paragraph and its "~~"
    # wraps; some versions open one paragraph and wrap it to the end of the
    # book — the Hashiya of Sulaymān al-Jamal (JK007041) as one unit of
    # 7,476,055 characters over 6,490 milestones; 168 units of 100,000
    # characters or more on the live census of 2026-12-28. The edition's
    # own finer division is the milestone (ms0001, ms0002 …: upstream's
    # running division of every text into spans of about 300 words, the
    # unit the corpus's text-reuse data cites), which the unit grain kept
    # only as an annotation.
    #
    # A unit over more than +limit+ milestones becomes one passage per
    # milestone span, cited <unit>.<milestone> (…JK007041-ara1:1.608.2.ms3127):
    # a milestone closes the span before it, so each piece is the text up to
    # its milestone and is named by it; the tail after the unit's last
    # milestone is named by the milestone that will close it (the last one's
    # number plus one, its padding kept). A unit within the limit keeps its
    # citation. The rule reads milestones, never a character count. The
    # pieces are cut from the unit's content, so a whole book read as one
    # "verse" because its first line opens with a hemistich (two units of
    # the held tree, TabyinHaqaiq's 3.2 million characters among them)
    # comes back as the prose it is, its "%" hemistich marks in place.
    module OpenitiMilestoneSplit
      # const: milestones a unit may run over before it is cited milestone by
      # milestone — every openiti unit of 100,000 characters or more runs
      # over 58 or more, and no unit within the limit reaches 100,000
      # characters (the longest 96,092; census of the held tree, 2026-12-28:
      # 186 units over the limit in 57 versions)
      SPLIT_MILESTONES = 57

      # One milestone span of a split unit: its +label+ (the milestone that
      # closes it), its +text+, the +milestone+ token that closes it inside
      # the unit (nil for the tail) and the +page_breaks+ that fall in it.
      Piece = Data.define(:label, :text, :milestone, :page_breaks)

      module_function

      # The unit's pieces in order when +unit+ (an OpenitiMarkdownParser::Unit)
      # runs over more than +limit+ milestones; nil otherwise. Empty
      # spans (a milestone at the unit's very start) mint no piece.
      def pieces(unit, limit:)
        return nil unless unit.milestones.size > limit

        bounds = unit.milestones.zip(unit.milestone_offsets)
        pieces = []
        start = 0
        bounds.each do |token, offset|
          pieces << piece(unit, token, start, offset, milestone: token)
          start = offset
        end
        pieces << piece(unit, successor(unit.milestones.last), start, unit.content.length, milestone: nil)
        pieces.compact
      end

      def piece(unit, label, start, finish, milestone:)
        text = unit.content[start...finish].strip
        return nil if text.empty?

        breaks = unit.page_breaks.zip(unit.page_break_offsets).filter_map do |page, offset|
          page if (offset > start || (start.zero? && offset.zero?)) && offset <= finish
        end
        Piece.new(label: label, text: text, milestone: milestone, page_breaks: breaks)
      end

      # ms0123 → ms0124 (the digits' padding kept).
      def successor(token)
        token.sub(/\d+\z/) { |digits| (digits.to_i + 1).to_s.rjust(digits.length, "0") }
      end
    end
  end
end
