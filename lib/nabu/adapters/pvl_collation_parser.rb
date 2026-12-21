# frozen_string_literal: true

require "nokogiri"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The parser family "pvl-collation": David J. Birnbaum's interlinear
    # collation of the Rus' Primary Chronicle (pvl.xml, djbpitt/pvl-collatex;
    # schema pvl.rnc beside it). The file is a list of <block column line>
    # — Ostrowski's citation of one line of the chronicle — each holding
    # the line as every witness reads it:
    #
    #   <block column="0" line="1">
    #     <manuscripts> <Lav>…</Lav> <Tro>…</Tro> <Rad>…</Rad> <Aka>…</Aka>
    #                   <Ipa>…</Ipa> <Xle>…</Xle> <Kom>…</Kom> <NAk>…</NAk>
    #                   <Tol>…</Tol> </manuscripts>
    #     <Bych>…</Bych> <Shakh>…</Shakh> <Likh>…</Likh>
    #     <paradosis> <Ost>…</Ost> </paradosis>
    #   </block>
    #
    # #parse reads the file ONCE (Reader-streamed — 9.6 MB, one block at a
    # time) and returns every witness's readings, so the adapter mints one
    # document per witness from one pass.
    #
    # == A reading's text (upstream's README: "Tags to ignore, with content
    # to keep" / "Elements to ignore")
    #
    # - text, <sup>/<sub> (the scribe's superscript and subscript letters,
    #   part of the word: лѣ<sup>т</sup> → лѣт), <problem> (the editor's
    #   doubtful reading) and <marginalia> (text written in the margin as
    #   the reading of this line) keep their content inline — except a
    #   <marginalia> holding only "page,line" (PAGE_LINE), the printed
    #   edition's own reference, which rides annotations "folios";
    # - <lb/> and <pb/> (the witness's line and page ends) contribute
    #   nothing — a break inside a word ("че<lb/>рноризца") joins it;
    # - <pageRef> (the folio or page the witness's text reaches, "1v",
    #   "99d,25") and <note> leave the text and ride annotations;
    # - <choice> (Ostrowski's paradosis offering alternatives): the first
    #   <option> is the text, every option rides annotations "choices";
    # - <omitted/>, <end/>, <textEnd/> and <blank/> carry no text.
    # Whitespace is editorial (the file's own header comment: "white space
    # is editorial, including word division"): runs collapse to one space.
    # A witness element whose text is empty (omitted, ended, or written
    # empty, <Bych/>) is no reading — counted per siglum in +absent+.
    #
    # An element the schema does not name raises ParseError: an unknown
    # tag is upstream drift to read, never text to guess at.
    class PvlCollationParser
      MANUSCRIPTS = %w[Lav Tro Rad Aka Ipa Xle Kom NAk Tol].freeze
      EDITIONS = %w[Bych Shakh Likh].freeze
      PARADOSIS = %w[Ost].freeze
      SIGLA = (MANUSCRIPTS + EDITIONS + PARADOSIS).freeze

      INLINE = %w[sup sub problem].freeze
      SILENT = %w[lb pb omitted end textEnd blank].freeze
      # A <marginalia> holding only "page,line" (559 in the file: Bych 165,
      # Likh 168, Shakh 122, Kom 5 …) is the printed edition's page and
      # line, not text written in a margin.
      PAGE_LINE = /\A\d+,\s*\d+\z/

      # One witness's reading of one block.
      Reading = Data.define(:citation, :text, :annotations)
      # readings: siglum => [Reading] in block order; absent: siglum =>
      # count of its textless elements; blocks: the block count.
      Result = Data.define(:readings, :absent, :blocks)

      def parse(path)
        readings = SIGLA.to_h { |siglum| [siglum, []] }
        absent = Hash.new(0)
        blocks = 0
        seen = {}
        each_block(path) do |block|
          blocks += 1
          citation = citation(block, path)
          raise Nabu::ParseError, "#{path}: block #{citation} occurs twice" if seen[citation]

          seen[citation] = true
          witnesses(block, path).each do |element|
            reading = reading(element, citation, path)
            reading ? readings[element.name] << reading : absent[element.name] += 1
          end
        end
        raise Nabu::ParseError, "#{path}: no <block> found" if blocks.zero?

        Result.new(readings: readings, absent: absent, blocks: blocks)
      end

      private

      def each_block(path)
        SourceRead.binary_file(path) do |io|
          Nokogiri::XML::Reader(io, nil, "UTF-8").each do |node|
            next unless node.name == "block" && node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT

            yield Nokogiri::XML(node.outer_xml, nil, "UTF-8", &:strict).root
          end
        end
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{path}: #{e.message}"
      end

      def citation(block, path)
        column = block["column"].to_s.strip
        line = block["line"].to_s.strip
        raise Nabu::ParseError, "#{path}: a <block> without column/line" if column.empty? || line.empty?

        "#{column}.#{line}"
      end

      # The witness elements of a block, wherever the schema nests them.
      def witnesses(block, path)
        elements = block.element_children.flat_map do |child|
          case child.name
          when "manuscripts", "paradosis" then child.element_children.to_a
          when *EDITIONS then [child]
          else raise Nabu::ParseError, "#{path}: unexpected <#{child.name}> in a block"
          end
        end
        unknown = elements.find { |element| !SIGLA.include?(element.name) }
        raise Nabu::ParseError, "#{path}: unknown witness <#{unknown.name}>" if unknown

        elements
      end

      def reading(element, citation, path)
        found = { text: +"", folios: [], notes: [], choices: [], marginalia: [], problems: [] }
        collect(element, found, path)
        text = Normalize.nfc(found[:text].gsub(/[[:space:]]+/, " ").strip)
        return nil if text.empty?

        Reading.new(citation: citation, text: text, annotations: annotations(found))
      end

      def collect(node, found, path)
        node.children.each do |child|
          if child.text? || child.cdata?
            found[:text] << child.text
          elsif child.element?
            element(child, found, path)
          end
        end
      end

      def element(child, found, path)
        case child.name
        when "marginalia"
          text = squeeze(child.text)
          return found[:folios] << text if text.match?(PAGE_LINE)

          found[:marginalia] << text
          collect(child, found, path)
        when *INLINE
          found[:problems] << squeeze(child.text) if child.name == "problem"
          collect(child, found, path)
        when *SILENT then nil
        when "pageRef" then found[:folios] << squeeze(child.text)
        when "note" then found[:notes] << squeeze(child.text)
        when "choice"
          options = child.xpath("option").map { |option| squeeze(option.text) }
          found[:text] << options.first.to_s
          found[:choices] << options
        else raise Nabu::ParseError, "#{path}: unknown element <#{child.name}> in a reading"
        end
      end

      def squeeze(text) = Normalize.nfc(text.gsub(/[[:space:]]+/, " ").strip)

      def annotations(found)
        {
          "folios" => found[:folios], "marginalia" => found[:marginalia], "problems" => found[:problems],
          "choices" => found[:choices], "notes" => found[:notes]
        }.transform_values { |values| values.reject { |value| value.respond_to?(:empty?) && value.empty? } }
         .reject { |_key, value| value.empty? }
      end
    end
  end
end
