# frozen_string_literal: true

require_relative "source_read"

module Nabu
  module Adapters
    # The sust-felt-txt reader: one volume of *Mordwinische Volksdichtung*
    # as the EMERALD-FELT text file (github.com/rueter/emerald,
    # emerald/fieldwork-and-early-literary-texts/<lang>_SUST_<n>.txt). See
    # Nabu::Adapters::MordvinFolkPoetry for the source; this class only
    # reads.
    #
    # == The file's layers (censused 2026-12-23, all eight files)
    #
    # Every file is the OCR text of a printed volume. Two of them mark the
    # volume's songs up as blocks with the song's attributes:
    #
    # - SUST 77 (vol. I): 130 blocks, each a `#<text …>` line and a
    #   `#<chap …>` line of attributes (title_myv, title_deu, genre_deu,
    #   author = the singer, author_geo, datefrom/dateto YYYYMMDD,
    #   interviewer, page_range, text_number, license …), closed by
    #   `#</text>`. The first 25 are proofread: per verse group
    #   `# sent_id = MYV-SUST-77-1:1`, `# pgno = 1`, `# text_orig = …`
    #   (Paasonen's transcription), `# text = …` (the editors' Cyrillic),
    #   `# text_deu = …` (the printed German), lines inside a group joined
    #   by a literal " \n ". The other 105 hold the page OCR between their
    #   header and their close, with `# aannotation ="no" pgNo="171"`
    #   scaffolding naming the page.
    # - SUST 161 (vol. V): 24 proofread blocks, a `<text` line with one
    #   attribute per line (id_myv, id_deu, genre_deu, interviewee,
    #   locale, recording_time, interviewer, page_range, text_number …)
    #   ending `license="NC">`, then per verse `# sent_id =` (empty),
    #   `# pgno="2" pgLi="0`, `# text_orig = …`, `# text_deu = …">`;
    #   footnotes as `<!-- … -->`; closed by `</text>`.
    #
    # Everything else is the uncorrected OCR of the printed page: the
    # Mordvin text and the German translation in turns, title pages,
    # prefaces, indexes, footnotes. It is cut into segments at blank lines
    # and at the printed page numbers ("— 19 —" in vols. I–IV, a bare
    # number line in vols. V–VIII); a segment after a dashed page number
    # carries it (a bare number line can be a verse number too, so it
    # cuts but names no page). #-lines there are the editors' scaffolding,
    # not text; vol. I's `# aannotation … pgNo="171"` names the page.
    class MordvinFolkPoetryParser
      # One marked-up song: its attributes, its verse records (proofread
      # songs) and its OCR segments (the rest).
      Song = Data.define(:attributes, :records, :segments) do
        def proofread? = records.any? { |record| !record.fields["text_orig"].to_s.empty? }
      end

      # One verse record of a proofread song.
      Record = Data.define(:fields)

      # One OCR segment: its text and the page number that opened it (or
      # the scaffolding last named; nil when none).
      Segment = Data.define(:text, :page)

      ATTRIBUTE = /([\w:]+)="([^"]*)"/
      TEXT_OPEN = /\A#?<text\b/
      TEXT_CLOSE = %r{\A#?</text>}
      FIELD = /\A# ?(sent_id|pgno|text_orig|text_deu|text)\s*=\s?(.*)\z/
      PAGE_NO = /pgNo="(\d+)"/
      PAGE_MARK = /\A\s*[—–-]+\s*(\d{1,3})\s*[—–-]+\s*\z/
      NUMBER_LINE = /\A\s*\d{1,3}\s*\z/
      TAG_LINE = %r{\A#?</?(?:chap|story|pg)\b}

      def initialize(path)
        @lines = SourceRead.utf8_file(path, label: "mordvin-folk-poetry").each_line(chomp: true).to_a
        @lines[0] = @lines[0].delete_prefix("﻿") unless @lines.empty?
      end

      # The marked-up songs, in file order.
      def songs
        scan unless @songs
        @songs
      end

      # The OCR segments outside every song, in file order.
      def segments
        scan unless @segments
        @segments
      end

      private

      def scan
        @songs = []
        outside = []
        index = 0
        while index < @lines.size
          if TEXT_OPEN.match?(@lines[index])
            song, index, spill = read_song(index)
            @songs << song
            outside.concat(spill)
          else
            outside << @lines[index]
            index += 1
          end
        end
        @segments = ocr_segments(outside)
      end

      # Reads one song from its opening line; returns [Song, next index,
      # spilled lines]. A proofread block upstream never closes (the last
      # of vol. V runs to the end of the file) ends at its last verse
      # record: the page OCR after it spills back to the volume.
      def read_song(index)
        attributes = {}
        index = read_header(index, attributes)
        records = []
        raw = []
        mark = 0
        in_comment = false
        while index < @lines.size && !TEXT_CLOSE.match?(@lines[index].strip)
          line = @lines[index]
          in_comment = comment_state(line.strip, in_comment)
          if !(in_comment || line.strip.end_with?("-->")) && (read_body_line(line, attributes, records, raw) == :field)
            mark = raw.size
          end
          index += 1
        end
        spill = []
        spill = raw.slice!(mark..) if index >= @lines.size && records.any?
        song = Song.new(attributes: attributes, records: records.map { |fields| Record.new(fields: fields) },
                        segments: ocr_segments(raw))
        [song, index + 1, spill]
      end

      def read_body_line(line, attributes, records, raw)
        stripped = line.strip
        if stripped.match?(/\A#?<(?:chap|story)\b/)
          stripped.scan(ATTRIBUTE) { |key, value| attributes[key] ||= value }
        elsif FIELD.match?(stripped)
          add_field(records, stripped)
          :field
        elsif !TAG_LINE.match?(stripped)
          raw << line
        end
      end

      # The header runs from the <text line to the first line that ends
      # ">" once an attribute has been read (161's first block opens on a
      # bare "<text>").
      def read_header(index, attributes)
        loop do
          line = @lines[index].to_s
          line.scan(ATTRIBUTE) { |key, value| attributes[key] ||= value }
          index += 1
          break if (line.rstrip.end_with?(">") && !attributes.empty?) || index >= @lines.size
        end
        index
      end

      def comment_state(line, in_comment)
        return !line.include?("-->") if line.start_with?("<!--")
        return false if in_comment && line.include?("-->")

        in_comment
      end

      def add_field(records, line)
        match = FIELD.match(line)
        key = match[1]
        records << {} if key == "sent_id" || records.empty?
        records.last[key] = clean_value(key, match[2].to_s)
      end

      # `# pgno="2" pgLi="0` → page 2; values lose 161's trailing `">`
      # and the literal " \n " line joints become newlines.
      def clean_value(key, value)
        return value.scan(/\d+/).first.to_s if key == "pgno"

        value.sub(/">\s*\z/, "").gsub(/\s*\\n\s*/, "\n").strip
      end

      def ocr_segments(lines)
        page = nil
        segments = []
        current = []
        flush = lambda do
          text = current.join("\n").strip
          segments << Segment.new(text: text, page: page) unless text.empty?
          current = []
        end
        lines.each do |line|
          if line.start_with?("#") || TAG_LINE.match?(line.strip) || TEXT_CLOSE.match?(line.strip)
            flush.call
            page = Regexp.last_match(1) if line =~ PAGE_NO
          elsif (mark = PAGE_MARK.match(line))
            flush.call
            page = mark[1]
          elsif NUMBER_LINE.match?(line)
            flush.call
            page = nil
          elsif line.strip.empty?
            flush.call
          else
            current << line.rstrip
          end
        end
        flush.call
        segments
      end
    end
  end
end
