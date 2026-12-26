# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Adapters
    # One book page of the Omoro Sōshi on Multilingual Wikisource, read
    # from its wikitext (hand-keyed, nothing transcluded). A book page is:
    #
    #   {{header …}}
    #   <the book's title line>
    #   ==<the melody (節), or blank: "== ==">==
    #   <book>-<number>（<number in the book>）
    #   <blank line>
    #   一<the song in a kanji-kana reading>        (a paragraph; may wrap)
    #   <blank line>
    #   一<the song in the manuscript's kana>       (a paragraph; may wrap)
    #   [＊<dance notation> / <small>a dated note</small>]
    #   [<a heading line: an occasion, a sub-book title, a tally (点数)>]
    #   … the next melody heading …
    #   [------ then the 1710 copy's colophon and its table of officials]
    #
    # Paragraphs are blank-line-separated runs of lines, joined as keyed
    # (a wrapped line joins without a separator: the wraps fall inside
    # words). Per song: one paragraph → the text; two or more → the first
    # is the reading, the second the text; any further paragraph is a
    # heading of the manuscript (kind :heading), which also becomes the
    # +section+ of the songs after it, as does a heading before a book's
    # first song. The first paragraph of the page is the book's title
    # (kind :title). ＊ lines (the こねり books' dance notation) ride
    # +gestures+, <small>/<big> lines (dated notes of when a song was
    # given) ride +notes+. The colophon's lines are kind :colophon, its
    # table rows' cells joined by a space. The verse-line mark ／, the
    # keyer's brackets 〔〕［］ and ＊ marks inside a song stay verbatim;
    # the two-part repeat mark the page builds out of a stacked <span>
    # becomes 〳〵.
    class OmoroWikitextParser
      Line = Data.define(:kind, :text, :reading, :book, :number, :in_book, :melody, :section, :gestures,
                         :notes) do
        def initialize(kind:, text:, reading: nil, book: nil, number: nil, in_book: nil, melody: nil, section: nil,
                       gestures: [], notes: [])
          super
        end
      end

      NUMBER = /\A(\d+)\s*[-－ー]\s*(\d+)\s*[（(](\d+)[）)]\z/
      MELODY = /\A==(.*)==\z/
      RULE = /\A-{4,}\z/
      REPEAT_MARK = %r{<span class="sfrac[^"]*"[^>]*><span[^>]*>〳</span><span[^>]*>〵</span></span>}
      NOTE_TAG = /\A<(small|big)>/
      BLANK = /\A[\s　]*\z/

      def parse(wikitext)
        @lines = []
        @melody = nil
        @section = nil
        @song = nil
        @paragraphs = []
        @current = nil
        @colophon = false
        body(wikitext).each_line { |raw| step(raw.chomp) }
        close_paragraph
        flush
        @lines
      end

      private

      def body(wikitext)
        text = wikitext.sub(/\A.*?^\}\}[ \t]*$/m, "")
        text = text.gsub(/\[\[Category:[^\]]*\]\]/, "").gsub(%r{</?div[^>]*>}, "")
        text.sub(/^==\s*links\s*==.*\z/m, "")
      end

      def clean(raw)
        text = raw.gsub(REPEAT_MARK, "〳〵").gsub(/<!--.*?-->/, "").gsub(%r{</?[a-z][^>]*>}i, "")
        Nabu::Normalize.nfc(text.gsub(/\A[\s　]+|[\s　]+\z/, ""))
      end

      def step(raw)
        return colophon(raw) if @colophon
        return close_paragraph if raw.match?(BLANK)

        stripped = raw.strip
        if stripped.match?(RULE)
          close_paragraph
          flush
          @colophon = true
        elsif (match = stripped.match(MELODY))
          close_paragraph
          flush
          melody = clean(match[1])
          @melody = melody.empty? ? nil : melody
        elsif (match = clean(stripped).match(NUMBER))
          close_paragraph
          flush
          @song = match.captures.map { |value| Integer(value, 10) }
          @extras = { gestures: [], notes: [] }
        elsif @song && stripped.start_with?("＊")
          close_paragraph
          @extras[:gestures] << clean(stripped)
        elsif @song && stripped.match?(NOTE_TAG)
          close_paragraph
          @extras[:notes] << clean(stripped)
        else
          (@current ||= +"") << clean(stripped)
        end
      end

      def close_paragraph
        return unless @current

        @paragraphs << @current unless @current.empty?
        @current = nil
      end

      # The paragraphs gathered since the last song number (or the page's
      # head) become the song and the headings after it.
      def flush
        paragraphs = @paragraphs
        @paragraphs = []
        if @song
          emit_song(paragraphs.first(2))
          headings(paragraphs.drop(2))
          @song = nil
        else
          headings(paragraphs)
        end
      end

      def emit_song(paragraphs)
        return if paragraphs.empty?

        book, number, in_book = @song
        @lines << Line.new(kind: :song, text: paragraphs.last, reading: paragraphs.size > 1 ? paragraphs.first : nil,
                           book: book, number: number, in_book: in_book, melody: @melody, section: @section,
                           gestures: @extras[:gestures], notes: @extras[:notes])
      end

      # Paragraphs outside a numbered song: the title, headings — and a run
      # of 一-paragraphs, which is a song the manuscript leaves unnumbered
      # (book 17's 番外, "outside the count").
      def headings(paragraphs)
        paragraphs.chunk_while { |a, b| a.start_with?("一") && b.start_with?("一") }.each do |run|
          if run.first.start_with?("一") && !@lines.empty?
            @lines << Line.new(kind: :song, text: run[1] || run[0], reading: run[1] ? run[0] : nil,
                               melody: @melody, section: @section)
            run.drop(2).each { |text| heading(text) }
          else
            run.each { |text| heading(text) }
          end
        end
      end

      def heading(text)
        if @lines.empty?
          @lines << Line.new(kind: :title, text: text)
        else
          @lines << Line.new(kind: :heading, text: text)
          @section = text
        end
      end

      # The colophon's prose lines and its table rows (cells joined by a
      # space), table markup dropped.
      def colophon(raw)
        line = raw.strip
        return if line.empty? || line.match?(/\A(\{\||\|-|\|\})/)

        text = clean(line.sub(/\A\|/, "")).split("||").map(&:strip).reject(&:empty?).join(" ")
        @lines << Line.new(kind: :colophon, text: text) unless text.empty?
      end
    end
  end
end
