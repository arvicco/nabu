# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # The runosong item-XML family: the shared shape of the two Finnic
    # folk-poetry archives' XML exports — SKVR (Suomen Kansan Vanhat Runot,
    # the Finnish Literature Society's skvr9A markup) and ERAB (the Estonian
    # runosong database of the Estonian Literary Museum). Both files are a
    # flat run of <ITEM nro="…"> records under one root (KOKONAISUUS /
    # COLLECTION), each with a <META> block (ID, LOC, COL, TMP, INF …) and a
    # <TEXT> block of verse lines <V> among headings and prose, optionally a
    # <REFS> block of the editors' notes. The family reads ONE item at a
    # time through Nokogiri::XML::Reader (ERAB's largest file is 44 MB): the
    # reader finds each <ITEM> and only that record's outer XML is built
    # into a tree.
    #
    # == What an item yields
    #
    # - +attributes+: the <ITEM> attributes verbatim (nro, and SKVR's p / y /
    #   k place, year and collector keys; ERAB's y year).
    # - +meta+: every <META> child element's text, whitespace-squeezed, by
    #   element name (a repeated name joins with " ; "); the nested INF
    #   children (ERAB's NIMI singer name, ELUL age line) ride under their
    #   own names too.
    # - +lines+: the <TEXT> children in order, each a Line of kind
    #     verse    <V>
    #     caption  <CPT> (a heading the edition prints over the poem) and
    #              ERAB's <LRYHM> (a song-group heading in the manuscript)
    #     prose    <L> (the singer's or collector's prose between lines)
    #     editorial SKVR's <K> (the editors' bracketed remarks, "a)" variant
    #              labels) and ERAB's in-text <REF> (a page or source remark)
    #   Text standing bare between those elements (ERAB leaves a line
    #   unwrapped now and then) is verse, one line per source line.
    #   Skipped, as layout and not text: <TYHI/> (an empty line, the stanza
    #   break) and <PAG> (a manuscript page marker) — a page marker's label
    #   rides on the following lines' +page+.
    # - Inside a line, the line-number marker <VNSUP> (SKVR prints every
    #   fifth line's number) becomes the line's +number+, and the note calls
    #   <REFNR> / <MRKSNR> leave the text: a call with a target (SKVR's
    #   target="#n1" → <REFTXT xml:id="n1">) resolves onto the line's
    #   +notes+, a call without one (ERAB's "*1") resolves to the note whose
    #   text opens with the same marker. Every other inline element (I, H,
    #   KA, SUP, SUB, SMALLCAPS, FR, REFR, U, FUNC) keeps its text.
    # - +notes+: the <REFS> notes no line called, in order.
    class RunosongXmlParser
      Line = Data.define(:kind, :text, :number, :notes, :page)
      Item = Data.define(:nro, :attributes, :meta, :lines, :notes)

      LINE_KINDS = {
        "V" => "verse", "CPT" => "caption", "LRYHM" => "caption",
        "L" => "prose", "K" => "editorial", "REF" => "editorial"
      }.freeze
      LAYOUT = %w[TYHI].freeze
      PAGE = "PAG"
      NUMBER = "VNSUP"
      CALLS = %w[REFNR MRKSNR].freeze
      SKIP_INLINE = ([NUMBER, PAGE] + CALLS).freeze

      # SKVR names its DTD by a SYSTEM id the repository does not ship
      # (skvr9A.dtd) and reuses note ids (xml:id="n1") in every item: the
      # reader neither loads nor validates, and stays quiet about the
      # file-wide id reuse, which is per item by construction.
      READER_OPTIONS = Nokogiri::XML::ParseOptions::BIG_LINES |
                       Nokogiri::XML::ParseOptions::NONET |
                       Nokogiri::XML::ParseOptions::NOWARNING |
                       Nokogiri::XML::ParseOptions::NOERROR

      # Yield each Item of the file at +path+ in file order (an Enumerator
      # without a block). +label+ names the source in errors.
      def each_item(path, label:)
        return enum_for(:each_item, path, label: label) unless block_given?

        SourceRead.binary_file(path) do |io|
          reader = Nokogiri::XML::Reader(io, path, "UTF-8", READER_OPTIONS)
          reader.each do |node|
            next unless node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT && node.name == "ITEM"

            yield build(Nokogiri::XML(node.outer_xml, nil, "UTF-8").root)
          end
        end
      rescue Nokogiri::XML::SyntaxError, ArgumentError, EncodingError => e
        raise Nabu::ParseError, "#{label}: #{path}: #{e.message}"
      end

      # Squeeze runs of whitespace to one space and strip.
      def self.squeeze(text)
        text.to_s.gsub(/[[:space:]]+/, " ").strip
      end

      private

      def build(item)
        notes = read_notes(item)
        called = []
        Item.new(
          nro: item["nro"].to_s,
          attributes: item.attributes.transform_values(&:value),
          meta: read_meta(item.at_xpath("META")),
          lines: read_lines(item.at_xpath("TEXT"), notes, called),
          notes: notes.reject { |note| called.include?(note) }.map { |note| note[:text] }
        )
      end

      def read_meta(meta)
        return {} if meta.nil?

        fields = Hash.new { |hash, key| hash[key] = [] }
        meta.element_children.each do |child|
          value = self.class.squeeze(child.text)
          fields[child.name] << value unless value.empty?
          child.element_children.each do |inner|
            inner_value = self.class.squeeze(inner.text)
            fields[inner.name] << inner_value unless inner_value.empty?
          end
        end
        fields.transform_values { |values| values.join(" ; ") }
      end

      def read_notes(item)
        refs = item.at_xpath("REFS")
        return [] if refs.nil?

        refs.element_children.filter_map do |note|
          text = self.class.squeeze(note.text)
          next if text.empty?

          { id: note["xml:id"] || note["id"], text: text }
        end
      end

      def read_lines(text_node, notes, called)
        return [] if text_node.nil?

        page = nil
        text_node.children.each_with_object([]) do |child, lines|
          if child.text? || child.cdata?
            lines.concat(bare_lines(child.text, page))
            next
          end
          next unless child.element?

          if child.name == PAGE
            page = self.class.squeeze(child.text)
            next
          end
          next if LAYOUT.include?(child.name)

          kind = LINE_KINDS.fetch(child.name, "verse")
          line = read_line(child, kind, notes, called, page)
          lines << line unless line.nil?
        end
      end

      # Text standing bare between the line elements (an ERAB line the
      # database left unwrapped: "Tere tatt vaglakott" between two <REF>
      # speaker labels) is verse, one line per source line.
      def bare_lines(text, page)
        text.split("\n").filter_map do |raw|
          line = self.class.squeeze(raw)
          next if line.empty?

          Line.new(kind: "verse", text: line, number: nil, notes: [], page: page)
        end
      end

      def read_line(node, kind, notes, called, page)
        number = node.at_xpath(".//#{NUMBER}")&.text&.strip
        line_notes = node.xpath(CALLS.map { |name| ".//#{name}" }.join(" | ")).filter_map do |call|
          note = resolve(call, notes)
          called << note if note
          note && note[:text]
        end
        text = self.class.squeeze(inline_text(node))
        return nil if text.empty?

        Line.new(kind: kind, text: text, number: number.to_s.empty? ? nil : number,
                 notes: line_notes, page: page)
      end

      def inline_text(node)
        node.children.map do |child|
          if child.text? || child.cdata?
            child.text
          elsif child.element? && !SKIP_INLINE.include?(child.name)
            inline_text(child)
          else
            ""
          end
        end.join
      end

      def resolve(call, notes)
        target = call["target"].to_s.delete_prefix("#")
        return notes.find { |note| note[:id] == target } unless target.empty?

        marker = self.class.squeeze(call.text)
        return nil if marker.empty?

        notes.find { |note| note[:text].start_with?("#{marker} ") || note[:text] == marker }
      end
    end
  end
end
