# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The MAM OSIS parser (parser family "mam-osis"): one book of
    # MAM-morphhb's single whole-Bible MAPM.xml → one Document, one passage
    # per verse, urn <doc-urn>:<chapter>.<verse> from the BHS-numbered
    # osisIDs ("Gen.1.1" → "1.1").
    #
    # == Streaming (CLAUDE.md: no DOM over ~5 MB)
    #
    # MAPM.xml is one 7.7 MB file holding all 39 books, so the parser is a
    # SAX handler that wakes at the requested <div type="book" osisID> and
    # stops reading at that div's end — never a DOM of the whole Bible.
    #
    # == Milestone verses and the running text
    #
    # Chapters and verses are milestones (sID/eID); the verse is the
    # character data between its two milestones, across the <p>, <lg> and
    # <l> containers the layout puts around it. The text is upstream's bytes
    # with only LAYOUT whitespace touched: every run of ASCII whitespace,
    # IDEOGRAPHIC SPACE (the setumah line opener) and EM SPACE (the mid-line
    # setumah and the shirah gaps, inline or as x-space segs) becomes one
    # space, and an <lb/> or poetic line boundary inside a verse is a space
    # too; the ends are trimmed. Everything else is byte-verbatim: MAM's
    # mark order, CGJ (U+034F), the NO-BREAK SPACE before a paseq, the
    # dual-cantillation combined text. hbo/arc ride the per-language NFC
    # exemption (Normalize::NFC_EXEMPT_LANGUAGES), so nothing reorders.
    #
    # == Segs and notes
    #
    # Every <seg> is running text verbatim (x-paseq, x-big / x-small /
    # x-suspended letters, x-reversednun, x-implicit-maqaf) — the OSHB
    # parser's rule — with one exception: x-good-ending, the liturgical
    # repetition of the penultimate verse at the end of Isaiah, Malachi,
    # Ecclesiastes and Lamentations, is not part of the verse and rides the
    # "good_ending" annotation instead.
    #
    # Ketiv and qere are BOTH running text: upstream sets the qere as an
    # x-qere seg in the text, not in a <note> (where OSHB's qere lives), and
    # MAM itself prints both. Their segs ride the "ketiv_qere" annotation
    # in document order, each { "type", "text" } verbatim (x-ketiv,
    # x-qere, x-ketiv-velo-qere "(…)", x-qere-velo-ketiv "[…]") — upstream
    # gives the pair in MAM's order, a qere sometimes first, so no pairing
    # is invented.
    #
    # <note> is apparatus, never running text: each rides the "notes"
    # annotation as { "type", "text" } (x-scroll-difference, x-slh-word,
    # x-silluq-before-meteg — Hebrew; variant — the English notes on where
    # MAM's own numbering differs from the BHS numbering used here).
    #
    # == Paragraphing and sections
    #
    # A break before a verse rides "break_before": two <lb/> = "petuhah",
    # one <lb/> with the setumah's IDEOGRAPHIC SPACE opener = "setumah", one
    # without = "break" (MAM's פפפ). Breaks inside a verse and the poetic
    # line levels (<l level>) are collapsed to a space — declared coarse.
    # A <div type="section"> (the Torah's 54 parashot, Psalms' five books)
    # rides "section" { "title", "scope" } on the verse its scope opens
    # with; the book's Hebrew title and its enclosing book groups (תורה,
    # נביאים, תרי עשר, …) ride the document metadata.
    #
    # == Language
    #
    # MAM carries no per-word language, so the Biblical Aramaic verses are
    # coded arc by the verse ranges below — the ranges the OSHB passages
    # already carry (their per-word majority, read from the held catalog):
    # Jer 10:11, Dan 2:4–7:28, Ezra 4:8–6:18 and 7:12–26. Gen 31:47's two
    # Aramaic words stay inside a Hebrew verse, as there. The document takes
    # the majority over its verses.
    class MamOsisParser
      ARAMAIC_RANGES = {
        "Jer" => [[[10, 11], [10, 11]]],
        "Dan" => [[[2, 4], [7, 28]]],
        "Ezra" => [[[4, 8], [6, 18]], [[7, 12], [7, 26]]]
      }.freeze

      # Layout whitespace (class note): ASCII whitespace, EM SPACE, IDEOGRAPHIC SPACE.
      LAYOUT_SPACE = /[ \t\r\n 　]+/
      SETUMAH_OPENER = "　"

      # Raised from the SAX handler once the requested book's div closes:
      # the rest of the file is never read.
      class BookDone < StandardError; end

      def parse(path, book:, urn:)
        handler = Handler.new(book: book, path: path)
        begin
          Nokogiri::XML::SAX::Parser.new(handler).parse_file(path)
        rescue BookDone
          nil
        end
        handler.raise_errors!
        build_document(handler, path: path, urn: urn, book: book)
      end

      private

      def build_document(handler, path:, urn:, book:)
        raise Nabu::ParseError, "#{path}: no <div type=\"book\" osisID=\"#{book}\">" unless handler.found
        raise Nabu::ParseError, "#{path}: book #{book} has no verses" if handler.verses.empty?

        passages = handler.verses.map { |verse| passage_fields(verse, book: book, path: path) }
        language = passages.map { |p| p[:language] }.tally.max_by { |_code, count| count }.first
        document = Nabu::Document.new(
          urn: urn, language: language, title: book, canonical_path: File.expand_path(path),
          metadata: document_metadata(handler, book: book)
        )
        passages.each_with_index do |fields, sequence|
          document << Nabu::Passage.new(urn: "#{urn}:#{fields[:tail]}", language: fields[:language],
                                        text: fields[:text], annotations: fields[:annotations],
                                        sequence: sequence)
        end
        document
      end

      def document_metadata(handler, book:)
        metadata = { "book" => book }
        metadata["hebrew_title"] = handler.book_title if handler.book_title
        metadata["book_groups"] = handler.book_groups unless handler.book_groups.empty?
        metadata
      end

      def passage_fields(verse, book:, path:)
        tail = verse[:osis_id].split(".", 2).last.to_s
        unless (match = tail.match(/\A(\d+)\.(\d+)\z/))
          raise Nabu::ParseError, "#{path}: verse osisID #{verse[:osis_id].inspect} is not Book.Chapter.Verse"
        end

        raw = verse[:raw]
        text = raw.gsub(LAYOUT_SPACE, " ").strip
        raise Nabu::ParseError, "#{path}: verse #{verse[:osis_id]} has no text" if text.empty?

        { tail: tail, text: text,
          language: language_for(book, match[1].to_i, match[2].to_i),
          annotations: annotations(verse, raw) }
      end

      def annotations(verse, raw)
        annotations = {}
        break_kind = break_before(verse[:lb_before], raw)
        annotations["break_before"] = break_kind if break_kind
        annotations["section"] = verse[:section] if verse[:section]
        annotations["ketiv_qere"] = verse[:ketiv_qere] unless verse[:ketiv_qere].empty?
        annotations["notes"] = verse[:notes] unless verse[:notes].empty?
        annotations["good_ending"] = verse[:good_ending] if verse[:good_ending]
        annotations
      end

      def break_before(count, raw)
        case count
        when 0 then nil
        when 1 then raw.lstrip.start_with?(SETUMAH_OPENER) ? "setumah" : "break"
        else "petuhah"
        end
      end

      def language_for(book, chapter, verse)
        ranges = ARAMAIC_RANGES.fetch(book, [])
        position = (chapter * 1000) + verse
        aramaic = ranges.any? do |(from_ch, from_v), (to_ch, to_v)|
          position.between?((from_ch * 1000) + from_v, (to_ch * 1000) + to_v)
        end
        aramaic ? "arc" : "hbo"
      end

      # The SAX state machine: collects the requested book's verses as raw
      # hashes. Defects are recorded and raised as one Nabu::ParseError after
      # the parse; BookDone ends the read at the book's close.
      class Handler < Nokogiri::XML::SAX::Document
        KETIV_QERE_SEGS = %w[x-ketiv x-qere x-ketiv-velo-qere x-qere-velo-ketiv].freeze
        GOOD_ENDING = "x-good-ending"

        attr_reader :verses, :found, :book_title, :book_groups

        def initialize(book:, path:)
          super()
          @book = book
          @path = path
          @verses = []
          @found = false
          @in_book = false
          @divs = []        # open divs: { type:, osis_id:, scope:, title: }
          @book_groups = []
          @book_title = nil
          @pending_section = nil
          @title = nil      # String buffer while inside a <title>
          @note = nil       # { "type", "text" } while inside a <note>
          @segs = []        # open segs: the tracked hash, or nil for a running-text seg
          @verse = nil
          @lb_count = 0
          @errors = []
        end

        def raise_errors!
          raise Nabu::ParseError, "#{@path}: #{@errors.first}" unless @errors.empty?
        end

        def start_element(name, attrs = [])
          attributes = attrs.to_h
          case name
          when "div" then open_div(attributes)
          when "title" then @title = +""
          else in_book_element(name, attributes) if @in_book
          end
        end

        def end_element(name)
          case name
          when "div" then close_div
          when "title" then close_title
          else in_book_end(name) if @in_book
          end
        end

        def characters(string)
          if @title
            @title << string
          elsif !@in_book
            nil
          elsif @note
            @note["text"] << string
          elsif @verse
            verse_characters(string)
          elsif !string.strip.empty?
            @errors << "stray character data #{string.strip.inspect} outside a verse in #{@book}"
          end
        end

        alias cdata_block characters

        def error(message)
          @errors << "malformed OSIS XML (#{message.strip})"
        end

        private

        def verse_characters(string)
          tracked = @segs.compact.last
          tracked["text"] << string if tracked
          @verse[:raw] << string unless tracked && tracked["type"] == GOOD_ENDING
        end

        def open_div(attributes)
          entry = { type: attributes["type"], osis_id: attributes["osisID"], scope: attributes["scope"], title: nil }
          @divs << entry
          return unless entry[:type] == "book" && entry[:osis_id] == @book

          @in_book = true
          @found = true
          # The root group is the edition's own name, never a book group.
          @book_groups = @divs.select { |d| d[:type] == "bookGroup" }.drop(1).filter_map { |d| d[:title] }
        end

        def close_div
          entry = @divs.pop
          return unless entry

          @pending_section = nil if entry[:type] == "section"
          raise BookDone if entry[:type] == "book" && @in_book
        end

        # A <title> names the innermost open div.
        def close_title
          text = @title.strip
          @title = nil
          owner = @divs.last
          return unless owner

          owner[:title] = text
          case owner[:type]
          when "book" then @book_title = text if @in_book
          when "section" then @pending_section = { "title" => text, "scope" => owner[:scope] } if @in_book
          end
        end

        def in_book_element(name, attributes)
          case name
          when "verse" then verse_milestone(attributes)
          when "lb" then line_break
          when "l" then @verse[:raw] << "\n" if @verse
          when "note" then @note = { "type" => attributes["type"].to_s, "text" => +"" }
          when "seg" then open_seg(attributes)
          end
        end

        def in_book_end(name)
          case name
          when "note" then close_note
          when "seg" then close_seg
          when "l" then @verse[:raw] << "\n" if @verse
          end
        end

        # Inside a verse a break is layout (a space); between verses it is
        # counted for the next verse's break_before.
        def line_break
          if @verse
            @verse[:raw] << "\n"
          else
            @lb_count += 1
          end
        end

        def verse_milestone(attributes)
          if attributes["sID"]
            @errors << "verse #{attributes['sID']} opens inside #{@verse[:osis_id]}" if @verse
            osis_id = attributes["osisID"].to_s
            @verse = { osis_id: osis_id, raw: +"", lb_before: @lb_count, section: section_for(osis_id),
                       ketiv_qere: [], notes: [], good_ending: nil }
            @lb_count = 0
          elsif attributes["eID"]
            @verses << @verse if @verse
            @verse = nil
          end
        end

        # The section rides the verse its scope opens with: "Gen.1.1-Gen.6.8"
        # opens at Gen.1.1; a chapter scope "Ps.1-Ps.41" at Ps.1.1.
        def section_for(osis_id)
          return nil unless @pending_section

          start = @pending_section["scope"].to_s.split("-", 2).first.to_s
          start = "#{start}.1" if start.count(".") == 1
          start == osis_id ? @pending_section : nil
        end

        def open_seg(attributes)
          type = attributes["type"].to_s
          tracked = (KETIV_QERE_SEGS.include?(type) || type == GOOD_ENDING) && @note.nil?
          @segs << (tracked ? { "type" => type, "text" => +"" } : nil)
        end

        def close_seg
          seg = @segs.pop
          return unless seg && @verse

          if seg["type"] == GOOD_ENDING
            @verse[:good_ending] = seg["text"].strip
          else
            @verse[:ketiv_qere] << seg
          end
        end

        def close_note
          note = @note
          @note = nil
          note["text"] = note["text"].strip
          if @verse
            @verse[:notes] << note
          else
            @errors << "a <note> outside any verse in #{@book}"
          end
        end
      end
    end
  end
end
