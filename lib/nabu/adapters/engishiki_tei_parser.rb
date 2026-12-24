# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # The engishiki-tei family: the National Museum of Japanese History's
    # TEI encoding of the Engishiki (延喜式校訂テキストデータセット, release
    # r02) — one file per book (巻) for the critical text, and files of the
    # same shape for the modern-Japanese (_ja) and English (_en)
    # translations. Every file carries the same <div> tree under the same
    # xml:ids (the editorialDecl: "各ファイルは、巻次およびデータ種別を明示した
    # ファイル名 … によって各テクスト間の対応関係を識別"), so a translation's
    # passage pairs with the original's by its id.
    #
    # == The units
    #
    # Inside the book div (type 巻, @n the book, @ana its offices) the
    # text-bearing divs are 首題 (the opening title), 式題 (a section's
    # heading: the office whose procedures follow), 条 (an article — the
    # code's unit, @n "39-1.1" or "24.76" as upstream numbers it, an empty
    # <head ana="…"> carrying its caption), 尾題 (the closing title), 本奥書
    # (the colophon of presentation, Enchō 5 (927), names in a layout
    # table) and 奥書 (a copyist's colophon). Each is one Unit, keyed by
    # its xml:id; the 式 div is a container only. A unit whose paragraphs
    # hold no text (book 39's empty 本奥書) is returned as empty — the
    # adapter counts and skips it.
    #
    # == Text
    #
    # The unit's <p> children, joined by newlines; <lb/> is a newline, a
    # table row a line with its non-empty cells joined by an ideographic
    # space (a space in the English), <pb/> nothing.
    # Every text node inside the paragraph counts — the interlinear notes
    # 〈…〉 are the edition's own text, and in book 24 they sit inside
    # <note> elements under <measure> (the commodity markup). The files are
    # pretty-printed, so whitespace inside the markup is layout: in the
    # original and the Japanese translation a whitespace run is dropped
    # where it touches a non-ASCII character and kept as one space between
    # two ASCII ones (so two adjacent names lose the space between them:
    # 〈正親 内膳〉 reads 〈正親内膳〉 — the files cannot tell layout from a
    # spacing the edition meant there); in the English it is one space,
    # with the space the printer left before , . ; : ! ? ) ] 〉 and after
    # ( [ 〈 dropped. <rt> (the
    # Japanese translation's ruby readings) leaves the text and rides as
    # "ruby" [{base, reading}].
    #
    # == Beside the text (annotations)
    #
    # caption (the 条's head @ana), n (upstream's article number), the
    # apparatus (each div-level <app>: lem with its witnesses, every rdg
    # with its witnesses, the editor's note), places (<placeName>: value
    # the place register's id from @corresp, form the text), offices
    # (<orgName>, the same shape), summary (the translations' <note
    # type="summary">, the article's gist) and notes (the English
    # translator's notes, [{target, text}]). The <measure> commodity
    # structure (book 24 and part of 23), the calculationRule notes and
    # the standOff registers are a declared residue: their text rides in
    # the passage, their structure does not.
    class EngishikiTeiParser
      TEI = { "t" => "http://www.tei-c.org/ns/1.0" }.freeze
      UNIT_TYPES = %w[首題 式題 条 尾題 本奥書 奥書].freeze
      MODES = %i[cjk english].freeze
      # A layout whitespace run touching a non-ASCII character on either side.
      CJK_SEAM = /(?<=[^\x00-\x7F])[ \t\r\n]+|[ \t\r\n]+(?=[^\x00-\x7F])/
      # Table cells on one line: the ideographic space (an ASCII one would
      # read as layout and drop between CJK characters).
      CELL_GAP = "　"
      SPACE_BEFORE = /\s+([,.;:!?)\]〉])/
      SPACE_AFTER = /([(\[〈])\s+/

      Unit = Data.define(:id, :type, :text, :annotations)
      Book = Data.define(:number, :offices, :units)

      # +mode+ :cjk (the original and the Japanese translation) or :english.
      def initialize(mode:)
        raise ArgumentError, "unknown mode #{mode.inspect}" unless MODES.include?(mode)

        @mode = mode
      end

      def parse(path, label: "engishiki")
        xml = Nokogiri::XML(SourceRead.utf8_file(path, label: label), &:strict)
        volume = xml.at_xpath("//t:text/t:body/t:div[@type='巻']", TEI) or
          raise Nabu::ParseError, "#{path}: no book div (type 巻) in the body"
        Book.new(number: book_number(volume), offices: volume["ana"].to_s.strip,
                 units: volume.xpath(".//t:div", TEI).select { |div| UNIT_TYPES.include?(div["type"]) }
                              .map { |div| unit(div) })
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{path}: #{e.message}"
      end

      private

      # The book's number: its @n, or — where the div carries none (book
      # 37's text file; its translation siblings carry n="37") — the digits
      # of upstream's own xml:id "volume<n>". Empty when neither says, which
      # the adapter's file-name check rejects.
      def book_number(volume)
        return volume["n"] if volume["n"]

        id = volume.attribute_with_ns("id", "http://www.w3.org/XML/1998/namespace")&.value.to_s
        id[/\Avolume(\d+)\z/, 1].to_s
      end

      def unit(div)
        id = div["xml:id"] || div.attribute_with_ns("id", "http://www.w3.org/XML/1998/namespace")&.value
        raise Nabu::ParseError, "a #{div['type']} div carries no xml:id" if id.to_s.empty?

        paragraphs = div.xpath("t:p", TEI)
        annotations = {}
        annotations["n"] = div["n"] if div["n"]
        caption = div.at_xpath("t:head/@ana", TEI)&.value.to_s.strip
        annotations["caption"] = caption unless caption.empty?
        summary = div.xpath("t:note[@type='summary']", TEI).map { |note| inline(note) }.reject(&:empty?)
        annotations["summary"] = summary.join("\n") unless summary.empty?
        notes = div.xpath("t:note[@type='translatorsNotes']", TEI).map do |note|
          { "target" => note["target"].to_s.delete_prefix("#"), "text" => inline(note) }
        end
        annotations["notes"] = notes unless notes.empty?
        apparatus = div.xpath("t:app", TEI).map { |app| apparatus_entry(app) }
        annotations["apparatus"] = apparatus unless apparatus.empty?
        names(paragraphs, "placeName", annotations, "places")
        names(paragraphs, "orgName", annotations, "offices")
        ruby = paragraphs.flat_map { |p| p.xpath(".//t:ruby", TEI).to_a }.map do |node|
          { "base" => inline(node.at_xpath("t:rb", TEI)), "reading" => inline(node.at_xpath("t:rt", TEI)) }
        end
        annotations["ruby"] = ruby unless ruby.empty?
        text = paragraphs.map { |p| block(p) }.reject(&:empty?).join("\n")
        Unit.new(id: id, type: div["type"], text: text, annotations: annotations)
      end

      def names(paragraphs, element, annotations, key)
        found = paragraphs.flat_map { |p| p.xpath(".//t:#{element}", TEI).to_a }.filter_map do |node|
          value = node["corresp"].to_s.split.first.to_s.delete_prefix("#")
          form = inline(node)
          next if form.empty?

          { "value" => value.empty? ? form : value, "form" => form }
        end
        annotations[key] = found unless found.empty?
      end

      def apparatus_entry(app)
        entry = {}
        lem = app.at_xpath("t:lem", TEI)
        if lem
          entry["lem"] = inline(lem)
          entry["lem_wit"] = witnesses(lem) unless witnesses(lem).empty?
          entry["cause"] = lem["cause"] if lem["cause"]
        end
        entry["type"] = app["type"] if app["type"]
        readings = app.xpath("t:rdg", TEI).map do |rdg|
          { "text" => inline(rdg), "wit" => witnesses(rdg) }
        end
        entry["readings"] = readings unless readings.empty?
        note = app.xpath("t:note", TEI).map { |n| inline(n) }.reject(&:empty?)
        entry["note"] = note.join("\n") unless note.empty?
        entry
      end

      def witnesses(node)
        node["wit"].to_s.split.map { |wit| wit.delete_prefix("#") }
      end

      # A paragraph's text: lines at <lb/> and table rows, each line cleaned.
      def block(node)
        lines = [+""]
        walk(node, lines)
        lines.map { |line| clean(line) }.reject(&:empty?).join("\n")
      end

      # One element's text on one line (an annotation value).
      def inline(node)
        return "" if node.nil?

        lines = [+""]
        walk(node, lines)
        clean(lines.join(" "))
      end

      def walk(node, lines)
        node.children.each do |child|
          if child.text? || child.cdata?
            lines.last << child.text
          elsif child.element?
            element(child, lines)
          end
        end
      end

      def element(child, lines)
        case child.name
        when "lb" then lines << +""
        when "pb", "rt", "anchor" then nil
        when "table" then table(child, lines)
        else walk(child, lines)
        end
      end

      def table(node, lines)
        node.xpath("t:row", TEI).each do |row|
          cells = row.xpath("t:cell", TEI).map { |cell| inline(cell) }.reject(&:empty?)
          lines << cells.join(@mode == :english ? " " : CELL_GAP)
          lines << +""
        end
      end

      def clean(text)
        cleaned = @mode == :english ? english(text) : cjk(text)
        Normalize.nfc(cleaned)
      end

      def cjk(text)
        text.gsub(CJK_SEAM, "").gsub(/[ \t\r\n]+/, " ").strip
      end

      def english(text)
        text.gsub(/\s+/, " ").gsub(SPACE_BEFORE, '\1').gsub(SPACE_AFTER, '\1').strip
      end
    end
  end
end
