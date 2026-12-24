# frozen_string_literal: true

require "nokogiri"
require_relative "errors"
require_relative "normalize"
require_relative "stext_layout"

module Nabu
  # The page reader and entry segmenter for P. N. Jenner's two Old Khmer
  # dictionaries (Pacific Linguistics 597 and 598, 2009): born-digital
  # PDFs (Word → Acrobat Distiller, Charis SIL) whose text layer keeps the
  # transliteration's diacritics whole. First consumer:
  # Nabu::Adapters::JennerKhmer.
  #
  # == The page, read from the stext layer (Nabu::StextLayout.fragments)
  #
  # One column. Every line is classed by its dominant font size, which the
  # book keeps strictly apart (measured on both volumes):
  #   10.02  the entry paragraph (headword, pronunciation, etymology,
  #          senses) — a new entry starts at the left margin with a BOLD
  #          Latin glyph (Khmer-script words inside etymologies are bold
  #          too, so a bold Khmer glyph never opens one)
  #    9.00  quotations from the inscriptions with their translation
  #    8.52  footnotes (numbered per page, the number raised)
  #    7.98  the attestations: K-numbers with date and edition
  #   ≥ 14   the book title and the letter headings (skipped)
  # The running head (top band) carries the printed folio; the thumb index
  # of letters in the outer margin is dropped by position.
  #
  # Raised digits: right after a bold glyph they number a homonym or a
  # variant (ka¹, *kar²); anywhere else they are footnote markers. Both are
  # kept as Unicode superscripts in the text, and each entry gathers the
  # footnotes its markers call, page by page (a footnote run over to the
  # next page's foot is joined back).
  module JennerKhmer
    # Extraction failure.
    class Error < Nabu::Error; end

    Glyph = Data.define(:char, :bold, :size, :raised)
    Line = Data.define(:kind, :x0, :y, :glyphs) do
      def text = glyphs.map(&:char).join
    end
    Page = Data.define(:index, :folio, :margin, :lines, :notes)
    # One entry as read off the pages: its lines by kind, the footnote
    # markers it carries ([page index, number]) and the folio it starts on.
    Record = Data.define(:folio, :lines, :markers)

    THUMB_INDEX_X = 0.88   # fraction of the page width: the outer thumb index
    HEAD_BAND = 45.0       # points from the page top: the running head
    RAISED_RATIO = 0.8     # a glyph this much smaller than its line is raised
    SUPERSCRIPTS = "⁰¹²³⁴⁵⁶⁷⁸⁹".chars.freeze

    module_function

    # The classed pages of an stext document. +first_index+ is the PDF
    # page number of its first page.
    def pages(xml, first_index:)
      Nokogiri::XML(xml).xpath("//page").each_with_index.map do |node, i|
        page(node, index: first_index + i)
      end
    end

    def page(node, index:)
      width = node["width"].to_f
      frags = StextLayout.fragments(node).reject { |f| f[:x0] > width * THUMB_INDEX_X }
      folio = nil
      lines = StextLayout.baseline_groups(frags).filter_map do |group|
        if group.first[:y1] < HEAD_BAND
          folio ||= running_head_folio(group)
          next
        end
        line(group)
      end
      margin = lines.select { |l| l.kind == :body }.map(&:x0).min
      Page.new(index: index, folio: folio, margin: margin, lines: lines.reject { |l| l.kind == :note },
               notes: lines.select { |l| l.kind == :note })
    end

    def running_head_folio(group)
      text = group.sort_by { |f| f[:x0] }.flat_map { |f| f[:chars].map { |c| c[:c] } }.join.strip
      (text[/\A(\d+)\s/, 1] || text[/\s(\d+)\z/, 1])&.to_i
    end

    def line(group)
      glyphs = []
      frags = group.sort_by { |f| f[:x0] }
      frags.each_with_index do |f, i|
        gap = i.positive? && f[:x0] - frags[i - 1][:x1] > 1.0
        glyphs << { c: " ", size: 0, bold: false } if gap && glyphs.any? && !glyphs.last[:c].match?(/\s/)
        f[:chars].each { |c| glyphs << { c: c[:c], size: c[:size], bold: c[:bold] } }
      end
      glyphs.shift while glyphs.any? && glyphs.first[:c].strip.empty?
      return nil if glyphs.empty?

      size = glyphs.reject { |g| g[:c].strip.empty? }.map { |g| g[:size] }.tally.max_by { |_, n| n }.first
      kind = kind(size)
      return nil if kind == :title

      Line.new(kind: kind, x0: frags.first[:x0], y: frags.first[:y1],
               glyphs: glyphs.map do |g|
                 Glyph.new(char: g[:c], bold: g[:bold], size: g[:size],
                           raised: g[:size].positive? && g[:size] < size * RAISED_RATIO && g[:c].match?(/\d/))
               end)
    end

    def kind(size)
      if size >= 14 then :title
      elsif size >= 9.6 then :body
      elsif size >= 8.75 then :example
      elsif size >= 8.25 then :note
      else :attestation
      end
    end

    # Feeds pages in order and closes records at each new headword.
    class Segmenter
      attr_reader :records, :notes, :anomalies

      def initialize
        @records = []
        @notes = {} # [page index, number] => text
        @current = nil
        @last_note = nil
        @anomalies = Hash.new(0)
      end

      # Pages must come in order; a gap (never in the books, only in a
      # trimmed sample) closes the open entry, so the next page's opening
      # lines are counted as orphans rather than glued onto it.
      def feed(page)
        @current = nil if @last_folio && page.folio && page.folio != @last_folio + 1
        @last_folio = page.folio
        page.lines.each { |line| take(page, line) }
        read_notes(page)
        self
      end

      # The footnote texts an entry's markers call, in marker order.
      def notes_for(record)
        record.markers.uniq.filter_map do |key|
          text = @notes[key]
          @anomalies[:unresolved_marker] += 1 if text.nil?
          text && [key.last, text]
        end
      end

      private

      def take(page, line)
        if head?(page, line)
          @current = Record.new(folio: page.folio, lines: [], markers: [])
          @records << @current
        elsif line.kind == :body && page.margin && line.x0 > page.margin + 30
          @anomalies[:section_label] += 1 # a centred letter heading
          return
        end
        if @current.nil?
          @anomalies[:orphan_line] += 1
          return
        end
        @current.lines << line
        markers(line).each { |n| @current.markers << [page.index, n] }
      end

      # A bold Latin glyph at the margin opening an entry-size line.
      def head?(page, line)
        return false unless line.kind == :body && page.margin && (line.x0 - page.margin).abs < 2.0

        first = line.glyphs.first
        first.bold && first.char.match?(/[\p{Latin}*ʼ]/) && !open_bracket?
      end

      # An etymology still open from the previous line (never a new entry).
      def open_bracket?
        return false if @current.nil?

        text = @current.lines.select { |l| l.kind == :body }.map(&:text).join
        text.count("[") > text.count("]")
      end

      # Raised digits not right after a bold glyph: footnote markers.
      def markers(line)
        numbers = []
        run = +""
        line.glyphs.each_with_index do |g, i|
          if g.raised && !(i.positive? && homonym_position?(line.glyphs, i))
            run << g.char
          else
            numbers << run.to_i unless run.empty?
            run = +""
          end
        end
        numbers << run.to_i unless run.empty?
        numbers
      end

      def homonym_position?(glyphs, index)
        prev = glyphs[0...index].reverse.find { |g| !g.raised }
        prev&.bold && prev.char.match?(/\p{Latin}/)
      end

      def read_notes(page)
        page.notes.each do |line|
          lead = line.glyphs.take_while { |g| g.raised || g.char.strip.empty? }.select(&:raised)
          if lead.any?
            number = lead.map(&:char).join.to_i
            @last_note = [page.index, number]
            @notes[@last_note] = line.glyphs.drop_while { |g| g.raised || g.char.strip.empty? }.map(&:char).join
          elsif @last_note
            @notes[@last_note] = JennerKhmer.join_lines([@notes[@last_note], line.text])
          else
            @anomalies[:orphan_note] += 1
          end
        end
      end
    end

    # Lines of one paragraph joined: a line-end hyphen between letters
    # closes up (Jenner's justified text breaks words "cere-/monial"),
    # anything else joins with one space.
    def join_lines(texts)
      texts.map(&:strip).reject(&:empty?).reduce(+"") do |acc, text|
        if acc.empty? then text.dup
        elsif acc.match?(/\p{Ll}-\z/) && text.match?(/\A\p{Ll}/) then acc.chop + text
        else "#{acc} #{text}"
        end
      end
    end

    # A line's text with raised digits as superscripts.
    def render(line)
      line.glyphs.map { |g| g.raised ? SUPERSCRIPTS.fetch(g.char.to_i) : g.char }.join
    end
  end
end
