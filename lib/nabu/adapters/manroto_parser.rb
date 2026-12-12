# frozen_string_literal: true

require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # Parser for the manroto-lines family: the Manchu Studies Group's
    # romanized Manbun rōtō (滿文老檔), one plain-text file, CRLF.
    #
    # == The format (censused over the whole file, 2026-12-13)
    #
    # 38,803 lines. A line opens with a nine-digit locator — reign (1 Taizu,
    # 2 Tiancong, 3 Chongde), fascicle (two digits), page (four digits,
    # running through the reign), line (two digits) — then a space and the
    # text ("101000102 # COOHA BE WAKI SEME …"). The file's first byte is a
    # stray "f" before the first locator, kept out of the locator. 223 lines
    # carry no locator: words that overflowed the previous line (a name's
    # second half, a lone "*"), joined back onto it with a space.
    #
    # Each fascicle opens with the archive's own heading line ("TONGKI FUKA
    # SINDAHA HERGEN I DANGSE;", the archive in dotted script); "# " opens
    # each record (3,630 in all), most of them dated in their opening
    # clause. Inline marks stay verbatim: "1/2" (the manuscript's page
    # turns), "---" and "< >" (lacunae), "*".
    #
    # == Romanization
    #
    # Möllendorff, in an ASCII encoding: the diacritic is a following
    # double quote — U" = Ū (22,391), S" = Š (7,478), Z" = Ž (81) — and
    # the apostrophe series stays as Möllendorff writes it (G'AI, K'O,
    # TS'ANJIYANG). The three letters are transcoded at the adapter
    # boundary (an encoding, the SLP1 → IAST precedent: lossless, and the
    # quote would otherwise cut every such word in two for search). The
    # rare quote after another letter (G"AI for G'AI, JAK"UN, KIRCERALI" —
    # 41 in all) is upstream's typing slip and stays verbatim. Upper case
    # throughout, as upstream types it.
    #
    # == Grain
    #
    # #parse_file reads the whole file once into fascicles (Fascicle), each
    # an ordered list of records (Record): the heading block before the
    # first "# " (when the fascicle has one) and one record per "# ". A
    # record's text is its lines, locators stripped, "\n"-joined; its
    # locator is its first line's.
    class ManrotoParser
      LINE = /\Af?(\d)(\d\d)(\d{4})(\d\d)(?: (.*))?\z/
      RECORD_MARK = "# "
      TRANSCODE = { 'U"' => "Ū", 'S"' => "Š", 'Z"' => "Ž" }.freeze
      TRANSCODE_PATTERN = Regexp.union(TRANSCODE.keys)

      Record = Data.define(:locator, :text, :heading)
      Fascicle = Data.define(:reign, :number, :records, :lines)

      # The ASCII-encoded Möllendorff letters → Unicode (see Romanization).
      def self.transcode(text)
        Normalize.nfc(text.gsub(TRANSCODE_PATTERN, TRANSCODE))
      end

      # {"<reign><fascicle>" (e.g. "101") => Fascicle}, in file order.
      def parse_file(path)
        fascicles = {}
        current = nil
        SourceRead.utf8_file(path, label: "manroto").each_line(chomp: true) do |line|
          current = step(fascicles, current, line, path)
        end
        raise ParseError, "#{path}: no locator lines" if fascicles.empty?

        fascicles.transform_values { |state| freeze(state) }
      end

      private

      def step(fascicles, current, line, path)
        match = line.match(LINE)
        return continuation(current, line, path) unless match

        key = "#{match[1]}#{match[2]}"
        state = fascicles[key] ||= { reign: Integer(match[1], 10), number: Integer(match[2], 10),
                                     records: [], lines: 0 }
        state[:lines] += 1
        text = match[5].to_s
        if text.start_with?(RECORD_MARK) || state[:records].empty?
          heading = !text.start_with?(RECORD_MARK)
          state[:records] << { locator: line[/\d{9}/], lines: [text.delete_prefix(RECORD_MARK)], heading: heading }
        else
          state[:records].last[:lines] << text
        end
        state
      end

      # A locator-less line: the previous line's overflow.
      def continuation(current, line, path)
        return current if line.strip.empty?
        raise ParseError, "#{path}: text before the first locator line" if current.nil?

        current[:lines] += 1
        lines = current[:records].last[:lines]
        lines[-1] = [lines[-1], line.strip].reject(&:empty?).join(" ")
        current
      end

      def freeze(state)
        records = state[:records].map do |record|
          text = self.class.transcode(record[:lines].map(&:rstrip).join("\n").strip)
          Record.new(locator: record[:locator], text: text, heading: record[:heading])
        end
        Fascicle.new(reign: state[:reign], number: state[:number],
                     records: records.reject { |record| record.text.empty? }, lines: state[:lines])
      end
    end
  end
end
