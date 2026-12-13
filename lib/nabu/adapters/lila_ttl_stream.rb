# frozen_string_literal: true

require "strscan"
require_relative "lila_ttl_parser"

module Nabu
  module Adapters
    # The streaming face of the lila-ttl parser family: the same Turtle
    # subset LilaTtlParser reads (its grammar, escapes and loud failures,
    # inherited unchanged), walked one PARAGRAPH at a time so a file too big
    # to hold as one string never is. Built for the Latin WordNet revision's
    # lwn31.ttl (47.8 MB, about 147,000 subject statements) — the family's
    # first file over the ~5 MB line where a whole-text scan stops being
    # acceptable.
    #
    # The paragraph is the unit the CIRCSE exports are written in: every
    # statement (and the @prefix block) is separated from the next by a
    # blank line. A paragraph is closed at a blank line only once its text
    # ends with the statement terminator '.', so a blank line that is not a
    # statement boundary would keep accumulating rather than cut a statement
    # in half (no census has met one; a triple-quoted literal spanning a
    # blank line would be the case). Prefixes persist across paragraphs.
    #
    #   LilaTtlStream.new.each_statement(lines) { |statement| … }
    #
    # +lines+ is any line enumerable (SourceRead.utf8_lines in the adapters,
    # an Array in tests); each Statement is the parent's Data value. A parse
    # failure names the line in the WHOLE file, not in the paragraph.
    class LilaTtlStream < LilaTtlParser
      def each_statement(lines, &block)
        return enum_for(:each_statement, lines) unless block

        @prefixes = {}
        @blank_serial = 0
        buffer = +""
        start_line = 1
        lines.each_with_index do |line, index|
          if line.strip.empty?
            next unless paragraph_complete?(buffer)

            parse_paragraph(buffer, start_line, &block)
            buffer = +""
            start_line = index + 2
          else
            start_line = index + 1 if buffer.empty?
            buffer << line
            buffer << "\n" unless line.end_with?("\n")
          end
        end
        parse_paragraph(buffer, start_line, &block) unless buffer.strip.empty?
      end

      private

      def paragraph_complete?(buffer)
        buffer.rstrip.end_with?(".")
      end

      def parse_paragraph(text, start_line, &)
        @scanner = StringScanner.new(text)
        @line_offset = start_line - 1
        out = []
        loop do
          skip_ws
          break if @scanner.eos?

          @scanner.check(/@prefix/) ? parse_prefix : parse_statement(out)
        end
        out.each(&)
      end

      def fail!(message)
        line = @scanner.string[0, @scanner.pos].count("\n") + 1 + @line_offset.to_i
        raise Nabu::ParseError, "lila-ttl: #{message} at line #{line}"
      end
    end
  end
end
