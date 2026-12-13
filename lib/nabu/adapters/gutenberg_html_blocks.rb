# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The block reader of the gutenberg-html parser family: walks one
    # Project Gutenberg HTML edition line by line and yields every <p> and
    # <h1>…<h6> element inside a region of the file as its own small
    # Nokogiri node — never a whole-file DOM (Clark Hall's edition is
    # 5.3 MB). A Gutenberg HTML book is flat: the dictionary body is a run
    # of sibling paragraphs and letter headings, so the element is the
    # natural grain and nothing between the elements (page-number spans,
    # wrapper divs) carries entry text.
    #
    # The region is two line patterns: +from+ (the first line matching it
    # opens the region, inclusive) and +to+ (the first later line matching
    # it closes it, exclusive). A region that never opens is a parse error —
    # the file is not the edition the parser was written against. Text is
    # NFC-normalized here, at the adapter boundary.
    class GutenbergHtmlBlocks
      include Enumerable

      OPEN_TAG = /<(p|h[1-6])(?=[\s>])[^>]*>/

      def initialize(path, from:, to:)
        @path = path
        @from = from
        @to = to
      end

      def each(&)
        return enum_for(:each) unless block_given?

        opened = false
        buffer = +""
        SourceRead.utf8_lines(@path, label: "gutenberg-html") do |line|
          if opened
            break if line.match?(@to)
          else
            next unless line.match?(@from)

            opened = true
          end
          buffer << line
          buffer = drain(buffer, &)
        end
        raise Nabu::ParseError, "gutenberg-html: #{@path}: region start #{@from.inspect} not found" unless opened
      end

      private

      # Yield every complete element in +buffer+; return what is left (an
      # element still open at the end of the line waits for more lines).
      def drain(buffer)
        loop do
          open = buffer.match(OPEN_TAG)
          return +"" unless open

          close_tag = "</#{open[1]}>"
          close = buffer.index(close_tag, open.end(0))
          return buffer[open.begin(0)..] unless close

          yield parse(buffer[open.begin(0)...(close + close_tag.size)])
          buffer = buffer[(close + close_tag.size)..]
        end
      end

      def parse(html)
        Nokogiri::HTML::DocumentFragment.parse(Nabu::Normalize.nfc(html)).children.find(&:element?)
      end
    end
  end
end
