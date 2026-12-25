# frozen_string_literal: true

require_relative "../normalize"
require_relative "../stext_layout"

module Nabu
  module Adapters
    # The page reader and entry segmenter of Shorto's *A Mon-Khmer
    # Comparative Dictionary* (Pacific Linguistics 579): mutool's styled
    # stext lines (Nabu::StextLayout) → records → DictionaryEntry values.
    # The adapter (ShortoMkcd) owns the fetch and the page ranges.
    #
    # == What the type says (measured on every body page)
    #
    # The book was set in Word with Charis SIL, and its styles carry the
    # structure: the etymon number and its reconstructions bold at the
    # margin ("†‡765 *wiŋ; *wiiŋ … to go round, turn."), the English gloss
    # italic; the supporting etymologies one paragraph each, opened by a
    # bold label "A:", "B:" … (a one-etymology entry may open with the
    # branch list instead), the language names roman, the cited forms bold
    # (bold italic for an orthographic transliteration — Old Mon c’aḥ, the
    # Khmer spelling caṁ’ās), their glosses italic. Remarks, the comparative
    # sources in parentheses, the Munda and Austronesian comparisons follow
    # as unlabeled paragraphs. Between entries stand index pointers for
    # variant reconstructions: "(*tiəʔ see 182 *tiəs blind.)".
    module ShortoMkcdParser
      Run = Data.define(:style, :text)

      # One visual line, its columns re-joined (the book is one column; the
      # stext reader halves every page).
      Line = Data.define(:x0, :y, :runs, :text, :small_first)

      Record = Data.define(:kind, :number, :page, :margin, :lines)

      HEAD_NUMBER = /\A(?:[AB])?\d+[a-z]?(?:\((?:I|II|III)\))?\z/
      LABEL = /\A[A-H](?:,\s*[A-H])*:/
      POINTER = /\A\(\s*\*.*?\bsee\b/
      # Running heads and the top folio sit above this line (points).
      TOP_BAND = 65.0
      # A lone number below this line is the bottom folio.
      FOOT_BAND = 740.0
      # Indent steps (points): heads at the margin, paragraphs +18, runovers +36.
      HEAD_SLACK = 9.0
      RUNOVER = 27.0

      module_function

      # Styled runs of a glyph sequence: bold italic :bi, bold :b, italic :i,
      # roman :r. Whitespace never opens a run (it joins the current one).
      def runs(glyphs)
        out = []
        glyphs.each do |g|
          style = style_of(g)
          if out.any? && (g.char.strip.empty? || out.last[0] == style)
            out.last[1] << g.char
          else
            out << [style, g.char.dup] # never the glyph's own string: runs grow in place
          end
        end
        out.map { |style, text| Run.new(style: style, text: text) }
      end

      def style_of(glyph)
        return :bi if glyph.bold && glyph.italic
        return :b if glyph.bold

        glyph.italic ? :i : :r
      end

      # The page's lines in reading order, the two halves the stext reader
      # cuts re-joined on their baseline; running heads, folios and the
      # footnote block dropped.
      def page_lines(page)
        rows = page.lines.sort_by { [_1.y, _1.x0] }.each_with_object([]) do |l, acc|
          if acc.any? && (l.y - acc.last.first.y).abs < StextLayout::BASELINE_BAND
            acc.last << l
          else
            acc << [l]
          end
        end
        lines = rows.map do |row|
          glyphs = row.sort_by(&:x0).each_with_index.flat_map do |l, i|
            i.zero? ? l.glyphs : [space_glyph(l)] + l.glyphs
          end
          first = glyphs.find { !_1.char.strip.empty? }
          text = glyphs.map(&:char).join
          Line.new(x0: row.map(&:x0).min, y: row.first.y, runs: runs(glyphs), text: text,
                   small_first: first&.small && first.char.match?(/\d/))
        end
        body = lines.reject { |l| l.y < TOP_BAND || (l.y > FOOT_BAND && l.text.strip.match?(/\A\d+\z/)) }
        foot = body.index { |l| l.small_first && l.y > 560 }
        foot ? body[0...foot] : body
      end

      # The book page printed on +page+: a lone number in the top band or at
      # the foot (the stext reader's own folio lift sees only the foot).
      def printed_folio(page)
        return page.folio if page.folio

        line = page.lines.find do |l|
          (l.y < TOP_BAND || l.y > FOOT_BAND) && l.text.strip.match?(/\A\d+\z/)
        end
        line ? Integer(line.text.strip, 10) : nil
      end

      def space_glyph(line)
        StextLayout::Glyph.new(char: " ", x0: line.x0, x1: line.x0, bold: false, italic: false, small: false)
      end

      # The etymon number when +line+ opens an entry: daggers aside, a bold
      # number at the margin followed by the reconstructions.
      #
      # A head set at the paragraph indent (a handful of pages) counts only
      # when its first reconstruction follows at once.
      def head_number(line, margin)
        return nil if line.x0 > margin + RUNOVER

        runs = line.runs.reject { |r| r.text.strip.empty? }
        runs = runs.drop(1) if runs.first && runs.first.text.strip.match?(/\A[†‡]+\z/)
        first = runs.first or return nil
        return nil unless %i[b bi].include?(first.style)

        token, rest = first.text.strip.split(/\s+/, 2)
        token = token.to_s.delete("†‡")
        return nil unless token.match?(HEAD_NUMBER)
        return nil if rest.nil? && runs[1].nil?
        return token if line.x0 <= margin + HEAD_SLACK

        following = rest || runs[1]&.text.to_s.strip
        return unless following.start_with?("*") && %i[b bi].include?(runs[rest ? 0 : 1].style)

        token
      end

      # The integer of an etymon number ("A36b" → 36, "538(II)" → 538).
      def ordinal(number) = number[/\d+/].to_i

      # Feeds pages; cuts records (entries and pointer blocks).
      class Segmenter
        attr_reader :records, :anomalies

        def initialize
          @records = []
          @open = nil
          @depth = 0
          @anomalies = Hash.new(0)
        end

        # A new part (Part 3, Appendix A, Appendix B) closes the open record:
        # the lines before its first head are its title.
        def part!
          close
          @last_number = nil
          @last_folio = nil
        end

        # A page that does not follow the last one (a trimmed sample) closes
        # the open record: its opening lines are some other entry's.
        def feed(page_lines, folio:)
          if @last_folio && folio && folio != @last_folio + 1
            close
            @last_number = nil
            @anomalies[:page_gaps] += 1
          end
          @last_folio = folio
          return if page_lines.empty?

          margin = page_lines.map(&:x0).min
          page_lines.each { |line| take(line, folio, margin) }
        end

        def finish
          close
          @records
        end

        private

        def take(line, folio, margin)
          if @open&.kind == :pointer && @depth.positive?
            @open.lines << line
            @depth += balance(line.text)
            close if @depth <= 0
            return
          end

          if (number = ShortoMkcdParser.head_number(line, margin)) && in_sequence?(number, line, margin)
            close
            @open = Record.new(kind: :entry, number: number, page: folio, margin: margin, lines: [line])
            @last_number = ShortoMkcdParser.ordinal(number)
            @anomalies[:indented_heads] += 1 if line.x0 > margin + HEAD_SLACK
          elsif line.x0 < margin + RUNOVER && line.text.strip.match?(POINTER)
            close
            @open = Record.new(kind: :pointer, number: nil, page: folio, margin: margin, lines: [line])
            @depth = balance(line.text)
            close if @depth <= 0
          elsif @open
            @open.lines << line
          else
            @anomalies[:lines_outside_entries] += 1
          end
        end

        def balance(text) = text.count("(") - text.count(")")

        # A head at the margin always opens an entry; an indented one only
        # when it continues the numbering (the next few numbers up).
        def in_sequence?(number, line, margin)
          return true if line.x0 <= margin + HEAD_SLACK

          return true if @last_number.nil?

          ordinal = ShortoMkcdParser.ordinal(number)
          ordinal > @last_number && ordinal <= @last_number + 5
        end

        def close
          @records << @open if @open
          @open = nil
          @depth = 0
        end
      end
    end
  end
end
