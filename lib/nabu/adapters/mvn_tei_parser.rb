# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The `mvn-tei` parser family: TEI written in the Huygens Institute's MVN
    # framework ("Manuscripten Verwerken in het Nederlands", root element
    # <MVN> in the TEI namespace; github.com/HuygensING/mvn-xml) — one witness
    # per file, verse by verse. First occupant: the controlcorpus of Middle
    # Dutch witnesses (middle-dutch-witnesses). Deliberately thin, like the
    # page-xml family: the family reads the header's msDesc and the verse
    # lines; what a witness MEANS (urns, language) stays in the adapter.
    #
    # - A verse is an <l n="…"> anywhere in the <text>; its text is read in
    #   two forms from the same nodes. The READING form takes <expan> of
    #   every <choice> (the editors' expansions, <ex> included); the
    #   DIPLOMATIC form takes <abbr>, each <g ref="#id"> rendered by the
    #   MVN character declaration's standard mapping (GLYPHS — the seven
    #   the censused files use; an unknown glyph fails the file loudly).
    #   Both keep <hi> (capitals, superscripts), <unclear>, <add>, <num> and
    #   <pc> content; both drop <del> (its forms are returned apart); a
    #   <gap> reads "[...]" (the editors' own damage mark in their working
    #   transcription). Whitespace runs collapse to one space.
    # - The msDesc parts are found anywhere below msDesc: one file (Rijmbijbel
    #   E) closes its <history> inside a stray <p>.
    # - Position: the last <pb n> and <lb n> before the verse in document
    #   order (folio, line on the page); the enclosing <lg n> (strophe) and
    #   inner <text n> (part).
    # - A body <note> marks a verse number the witness lacks ("Line_number
    #   0041 is missing"); the notes are counted, never verses.
    class MvnTeiParser
      NS = { "t" => "http://www.tei-c.org/ns/1.0" }.freeze

      # The MVN charDecl's "standard" mapping for every glyph the corpus
      # uses (charDecl.xml, read 2026-12-30).
      GLYPHS = {
        "apomod" => "ʼ", # ABBREVIATION SIGN APOSTROPHE
        "bar" => "̅",    # COMBINING ABBREVIATION MARK BAR ABOVE
        "etfin" => "ꝫ",  # LATIN ABBREVIATION SIGN FINAL ET
        "pbardes" => "ꝑ", # LATIN SMALL LETTER P WITH STROKE THROUGH DESCENDER
        "pflour" => "ꝓ", # LATIN SMALL LETTER P WITH FLOURISH
        "rrot" => "ꝛ",   # LATIN SMALL LETTER R ROTUNDA
        "usmod" => "ꝰ"   # LATIN ABBREVIATION SIGN SPACING RAISED US
      }.freeze
      GAP = "[...]"

      Holding = Data.define(:settlement, :institution, :idno)
      Verse = Data.define(:n, :reading, :diplomatic, :folio, :line, :strophe, :part, :deleted)
      Witness = Data.define(:title, :ms_name, :holdings, :form, :orig_place, :orig_date, :not_before,
                            :not_after, :verses, :missing)

      def parse_xml(xml, label:)
        doc = Nokogiri::XML(xml, &:strict)
        root = doc.at_xpath("/t:MVN", NS) or raise Nabu::ParseError, "#{label}: no MVN root element"
        text = root.at_xpath("t:text", NS) or raise Nabu::ParseError, "#{label}: no <text>"
        header(root).merge(body(text, label)).then { |fields| Witness.new(**fields) }
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{label}: malformed XML: #{e.message}"
      end

      private

      def header(root)
        ms = root.at_xpath("t:teiHeader/t:fileDesc/t:sourceDesc/t:msDesc", NS)
        date = ms&.at_xpath(".//t:history/t:origin/t:origDate", NS)
        {
          title: squeeze(root.at_xpath("t:teiHeader/t:fileDesc/t:titleStmt/t:title", NS)&.text),
          ms_name: squeeze(ms&.at_xpath("t:msIdentifier/t:msName", NS)&.text),
          holdings: holdings(ms),
          form: ms&.at_xpath(".//t:physDesc/t:objectDesc", NS)&.[]("form"),
          orig_place: squeeze(ms&.at_xpath(".//t:history/t:origin/t:origPlace", NS)&.text),
          orig_date: squeeze(date&.text),
          not_before: date&.[]("notBefore"),
          not_after: date&.[]("notAfter")
        }
      end

      # msIdentifier lists settlement/institution/idno triples in order (a
      # print held in several libraries names each copy).
      def holdings(ms_desc)
        return [] unless ms_desc

        nodes = ms_desc.xpath("t:msIdentifier/t:settlement | t:msIdentifier/t:institution | t:msIdentifier/t:idno", NS)
        nodes.slice_before { |node| node.name == "settlement" }.map do |group|
          fields = group.to_h { |node| [node.name, squeeze(node.text)] }
          Holding.new(settlement: fields["settlement"], institution: fields["institution"], idno: fields["idno"])
        end
      end

      def body(text, label)
        verses = []
        folio = nil
        line = nil
        # Nokogiri#traverse is post-order, which keeps sibling order: a
        # <pb>/<lb> (always outside a verse) is seen before the verses after it.
        text.traverse do |node|
          next unless node.element?

          case node.name
          when "pb" then folio = node["n"]
          when "lb" then line = node["n"]
          when "l" then verses << verse(node, folio, line, label)
          end
        end
        missing = text.xpath(".//t:note", NS).count { |note| note.text.match?(/\ALine_number \S+ is missing\z/) }
        { verses: verses, missing: missing }
      end

      def verse(node, folio, line, label)
        n = node["n"] or raise Nabu::ParseError, "#{label}: a verse without its n"
        deleted = node.xpath(".//t:del", NS).map { |del| squeeze(del.text) }.reject(&:empty?)
        Verse.new(n: n, reading: squeeze(render(node, :reading, label)),
                  diplomatic: squeeze(render(node, :diplomatic, label)), folio: folio, line: line,
                  strophe: node.ancestors.find { |a| a.name == "lg" }&.[]("n"), part: inner_part(node),
                  deleted: deleted)
      end

      def inner_part(node)
        node.ancestors.find { |a| a.name == "text" && a["n"] }&.[]("n")
      end

      def render(node, mode, label)
        node.children.map do |child|
          if child.text? then child.text
          elsif child.element? then render_element(child, mode, label)
          else ""
          end
        end.join
      end

      def render_element(element, mode, label)
        case element.name
        when "choice"
          pick = element.at_xpath(mode == :reading ? "t:expan" : "t:abbr", NS)
          pick ? render(pick, mode, label) : ""
        when "g" then glyph(element, mode, label)
        when "gap" then GAP
        when "del", "note" then ""
        else render(element, mode, label)
        end
      end

      def glyph(element, mode, label)
        return render(element, mode, label) if mode == :reading

        id = element["ref"].to_s.delete_prefix("#")
        GLYPHS.fetch(id) { raise Nabu::ParseError, "#{label}: glyph #{id.inspect} has no mapping" }
      end

      def squeeze(text)
        text.to_s.gsub(/\s+/, " ").strip
      end
    end
  end
end
