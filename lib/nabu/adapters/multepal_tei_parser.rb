# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The Multepal TEI of the Popol Wuj (github.com/Multepal/popolwuj-original,
    # xom-all-flat-mod-pnums.xml) — the `multepal-tei` family. Read 2026-12-25
    # on commit b97020ee7ae2 (the whole file, 810,889 bytes):
    #
    #   <body>
    #     <div xml:lang="quc" type="column">   the K'iche' column of Ayer MS 1515
    #       <p xml:id="p01"> … </p>            numbered paragraphs (p01 … p97)
    #       <p> … </p>                         unnumbered ones (the closing lists)
    #     <div xml:lang="spa" type="column">   Ximénez's Spanish column
    #       <p corresp="#p01"> … </p>          pointing at the K'iche' paragraph
    #
    # Inside a paragraph: <pb xml:id="xom-f01-s1"/> (Spanish: corresp=) opens
    # a folio side, <lb n="…"/> a manuscript line; <pc> –</pc> at a line end is
    # the scribe's hyphen; <note> is marginal matter (chapter heads, paragraph
    # numbers, pagination, the encoders' notes); <del> struck text; <choice>
    # holds <abbr> and <expan>; <rs ana="TOPIC"> marks a name or theme.
    #
    # == Text
    #
    # The paragraph as the manuscript reads it: the lines joined with a space,
    # a hyphenated line end joined without one (the word whole again), struck
    # text and marginal notes left out, abbreviations as written (the
    # expansion rides in the "expansions" annotation), additions, corrections
    # and unclear readings kept, the letters of the copy (ꜩ, ꜫ, ÿ) kept.
    #
    # == Keys
    #
    # A K'iche' paragraph's key is its xml:id; a Spanish one's its corresp
    # without the "#". An unnumbered paragraph takes the last key before it
    # with ".1", ".2" … ("p88.1"), so the two columns pair by key where the
    # encoders numbered them, and a key repeated inside one column takes "#2".
    class MultepalTeiParser
      TEI = "http://www.tei-c.org/ns/1.0"
      XML_NS = "http://www.w3.org/XML/1998/namespace"
      SKIPPED = %w[note del gap].freeze
      FOLIO = /f(\d+)-s([12])\z/

      Paragraph = Data.define(:key, :text, :folio, :line, :folio_end, :topics, :expansions)

      # The column div's paragraphs for +language+ ("quc" or "spa"), in order.
      def paragraphs(path, language:)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "multepal-tei"), &:strict)
        column = doc.xpath("//t:body/t:div", "t" => TEI).find { |div| lang_of(div) == language }
        raise Nabu::ParseError, "multepal-tei: #{path}: no #{language} column" if column.nil?

        state = { folio: nil }
        keys = Keys.new
        column.xpath("t:p", "t" => TEI).filter_map do |para|
          key = keys.next(para["xml:id"] || para["corresp"].to_s.delete_prefix("#"))
          paragraph(para, key, state)
        end
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "multepal-tei: #{path}: #{e.message}"
      end

      # The folio label of a pb id or corresp ("xom-f01-s2" → "1v").
      def self.folio(ref)
        match = FOLIO.match(ref.to_s) or return nil
        "#{Integer(match[1], 10)}#{match[2] == '1' ? 'r' : 'v'}"
      end

      # Paragraph keys: the numbered ones as given; an unnumbered one after
      # the last given key, dotted; a repeat marked "#n".
      class Keys
        def initialize
          @last = "p00"
          @tail = 0
          @seen = Hash.new(0)
        end

        def next(given)
          if given.to_s.empty?
            @tail += 1
            key = "#{@last}.#{@tail}"
          else
            @last = given
            @tail = 0
            key = given
          end
          count = (@seen[key] += 1)
          count > 1 ? "#{key}##{count}" : key
        end
      end

      private

      def lang_of(div)
        div.attribute_with_ns("lang", XML_NS)&.value || div["lang"]
      end

      def paragraph(para, key, state)
        reader = Reader.new(state)
        reader.walk(para)
        text = Nabu::Normalize.nfc(reader.text)
        return nil if text.empty?

        Paragraph.new(key: key, text: text, folio: reader.first_folio || state[:folio], line: reader.first_line,
                      folio_end: state[:folio], topics: reader.topics.uniq, expansions: reader.expansions)
      end

      # One paragraph's walk: the text buffer, the hyphen join, the folio
      # and line where the paragraph's text begins, its topics and
      # abbreviation expansions.
      class Reader
        attr_reader :topics, :expansions, :first_folio, :first_line

        def initialize(state)
          @state = state
          @buffer = +""
          @join = false
          @topics = []
          @expansions = []
          @first_folio = nil
          @first_line = nil
        end

        def text = @buffer.gsub(/[[:space:]]+/, " ").strip

        def walk(node)
          node.children.each { |child| visit(child) }
        end

        private

        def visit(node)
          if node.text?
            add(node.text)
          elsif node.element?
            element(node)
          end
        end

        def element(node)
          case node.name
          when *SKIPPED then nil
          when "pb" then @state[:folio] = MultepalTeiParser.folio(node["xml:id"] || node["corresp"]) || @state[:folio]
          when "lb" then line_break(node)
          when "pc" then @join = true
          when "choice" then choice(node)
          when "rs"
            @topics << node["ana"] if node["ana"]
            walk(node)
          else walk(node)
          end
        end

        def line_break(node)
          @first_line ||= node["n"] if @first_folio.nil? && node["n"]
          @first_folio ||= @state[:folio]
          add(" ") unless @join
        end

        # The abbreviation as written; the expansion beside it.
        def choice(node)
          abbr = node.at_xpath("t:abbr", "t" => TEI)
          expan = node.at_xpath(".//t:expan", "t" => TEI)
          return walk(node) if abbr.nil?

          written = abbr.children.reject { |child| child.element? && child.name == "expan" }
          written.each { |child| visit(child) }
          short = squeeze(written.map(&:text).join)
          long = expan && squeeze(expan.xpath("text()|*[not(self::t:abbr)]", "t" => TEI).map(&:text).join)
          @expansions << { "abbr" => short, "expan" => long } if long && !long.empty? && long != short
        end

        def add(raw)
          if @join
            return if raw.strip.empty?

            @buffer = @buffer.rstrip
            raw = raw.lstrip
            @join = false
          end
          @buffer << raw
        end

        def squeeze(text) = Nabu::Normalize.nfc(text.gsub(/[[:space:]]+/, " ").strip)
      end
      private_constant :Reader
    end
  end
end
