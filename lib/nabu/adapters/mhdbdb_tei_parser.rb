# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The MHDBDB TEI dialect (the Mittelhochdeutsche Begriffsdatenbank's
    # tei/<SIGLE>.tei.xml files, schema/mhdbdb.rnc upstream): one parser for
    # the header facts and a streaming body reader. The adapter
    # (Adapters::Mhdbdb) owns identity, the authority lookups, dating and
    # the fetch; this class only reads what one file says.
    #
    # == The header
    #
    # Read with a DOM over the header alone (the file is cut at
    # </teiHeader>, so a 63 MB text costs one small parse): the sigle, the
    # titles, the authors, the work id (msIdentifier/@corresp into
    # works.xml), the work's external ids, the first edition record
    # (biblStruct: edition title, editors, imprint year, place and
    # publisher), the e-text's provenance, the availability block (status,
    # licence, the display marker), the language idents, the genre
    # categories of the classDecl taxonomy (leaf and parent apart) and the
    # editorial notes of encodingDesc/editorialDecl/normalization.
    #
    # == The body (TEI-MODEL.md §3, read 2026-12-13)
    #
    # Upstream encodes verse as <l n> (inside <lg type="stanza" n> and
    # <div n> where the edition has them) and prose as <p> with <lb n/>
    # line beginnings under <pb n/> pages (and <cb n/> columns). The unit
    # is the edition's line in both: one per <l n>, one per <lb> (running
    # to the next <lb> or the end of its block). An <l> WITHOUT @n is no
    # line (the Wenzelsbibel wraps runs of <lb> lines in one): it is
    # transparent, its <lb> lines are the units. Words outside any line (a
    # <head> or <note> without line markup, a paragraph's words before
    # its first <lb>) form a unit of their own (kind head / note / loose).
    #
    # Each unit carries its citation context — page, column, the
    # enclosing <div>/<lg> with their @n and sibling ordinal — and ::cite
    # picks ONE scheme per document: the first of SCHEMES under which the
    # document's lines cite uniquely (else the one with the fewest
    # repeats). The edition's own numbering decides, never a fixed rule:
    #
    #   numbered          div/lg @n + line @n     Parzival 1.1 (Dreißiger
    #                                             1, line 1), Nibelungenlied
    #                                             C 1.1 (stanza 1, line 1)
    #   page              page + the above        prose 401.1; verse whose
    #                                             line numbers restart per
    #                                             page
    #   page-column       page + column + above   the Wenzelsbibel's 2r.b.37
    #   …-ordinal         the same, an unnumbered div/lg taking its
    #                     position among its siblings (stanzas an edition
    #                     prints without numbers)
    #
    # A line inside a <head> cites as "head.<n>" unless upstream already
    # spells it "h_<n>"; head / note / loose units cite as their kind
    # ("x" for loose). Heading lines never steer the scheme choice.
    #
    # Text: <w> and <pc> in document order; <pc join="left"> attaches to
    # the preceding token, join="right" to the following one; a <gap/>
    # renders "[…]" (the reading view's own rendering of a lost passage);
    # <caesura/>, <pb/>, <cb/> and <milestone/> carry no text; bare text
    # outside <w>/<pc> is kept verbatim and counted.
    class MhdbdbTeiParser
      TEI_NS = "http://www.tei-c.org/ns/1.0"
      NS = { "t" => TEI_NS }.freeze
      GAP_TEXT = "[…]"
      JOINS_LEFT = %w[left both].freeze
      JOINS_RIGHT = %w[right both].freeze

      Header = Data.define(
        :sigle, :title, :titles, :authors, :work_id, :ids, :edition, :etext, :status, :licence,
        :display_marker, :languages, :genres, :genre_parents, :notes
      )

      # One citable unit: its kind (:verse, :line, :head, :note, :loose),
      # its own @n, whether it stands inside a <head>, its page and column,
      # the enclosing containers ([@n or nil, sibling ordinal], outermost
      # first), the rendered text and the token records.
      Unit = Data.define(:kind, :n, :head, :page, :column, :containers, :text, :tokens) do
        def line? = %i[verse line].include?(kind) && !head
      end

      # Counters over one body: bare text pieces outside <w>/<pc>, gaps,
      # units without a line element, and the <w> elements.
      Census = Data.define(:bare_text, :gaps, :loose_units, :words, :lemmatized)

      # The citation schemes in order of preference (class note).
      SCHEMES = {
        "numbered" => [],
        "page" => %i[page],
        "page-column" => %i[page column],
        "ordinal" => %i[ordinal],
        "page-ordinal" => %i[page ordinal],
        "page-column-ordinal" => %i[page column ordinal]
      }.freeze

      # [refs (one string per unit), scheme name, repeats among the line
      # units] — the first scheme under which the lines cite uniquely,
      # else the one with the fewest repeats (the earlier wins a tie).
      # Repeats are left to the caller to disambiguate.
      def self.cite(units)
        lines = units.select(&:line?)
        best = nil
        SCHEMES.each do |name, parts|
          repeats = lines.size - lines.map { |unit| ref(unit, parts) }.uniq.size
          best = [name, parts, repeats] if best.nil? || repeats < best[2]
          break if repeats.zero?
        end
        [units.map { |unit| ref(unit, best[1]) }, best[0], best[2]]
      end

      def self.ref(unit, parts)
        out = []
        out << unit.page if parts.include?(:page) && unit.page
        out << unit.column if parts.include?(:column) && unit.column
        unit.containers.each do |n, ordinal|
          value = n || (ordinal.to_s if parts.include?(:ordinal))
          out << value if value
        end
        (out + tail(unit)).map { |part| part.to_s.strip.gsub(/\s+/, "_") }.join(".")
      end

      def self.tail(unit)
        case unit.kind
        when :verse, :line
          n = unit.n || "~"
          unit.head && !n.start_with?("h") ? ["head", n] : [n]
        when :loose then ["x"]
        else [unit.kind.to_s]
        end
      end

      # +token+ is called with (attributes hash, form) for every <w> and
      # returns the token record the unit carries.
      def initialize(token: ->(attrs, form) { attrs.merge("form" => form) })
        @token = token
      end

      # The header facts of +path+ (a Header).
      def header(path)
        doc = Nokogiri::XML(header_xml(path))
        Header.new(
          sigle: text_at(doc, "//t:msIdentifier/t:idno[@type='sigle']"),
          title: text_at(doc, "//t:titleStmt/t:title"),
          titles: doc.xpath("//t:titleStmt/t:title", NS).map { |t| squish(t.text) },
          authors: doc.xpath("//t:titleStmt/t:author", NS).map { |a| { "name" => squish(a.text), "ref" => a["ref"] } },
          work_id: doc.at_xpath("//t:msIdentifier/@corresp", NS).to_s.split("#").last,
          ids: doc.xpath("//t:msIdentifier/t:idno[@type!='sigle']", NS).to_h { |i| [i["type"], squish(i.text)] },
          edition: edition(doc), etext: etext(doc), **availability(doc),
          languages: doc.xpath("//t:profileDesc/t:langUsage/t:language", NS).map { |l| l["ident"] },
          genres: genre_labels(doc, parent: false), genre_parents: genre_labels(doc, parent: true),
          notes: doc.xpath("//t:editorialDecl/t:normalization/t:p", NS).map { |p| squish(p.text) }.reject(&:empty?)
        )
      end

      # Streams the body's units to the block in document order; returns
      # the Census.
      def body(path, &)
        state = BodyState.new(@token, &)
        SourceRead.binary_file(path) do |io|
          Nokogiri::XML::Reader(io, path).each { |node| state.visit(node) }
        end
        state.finish
      end

      private

      # The bytes up to and including </teiHeader>, closed as a document.
      def header_xml(path)
        head = +""
        SourceRead.utf8_lines(path, label: "MHDBDB text header") do |line|
          head << line
          break if line.include?("</teiHeader>")
        end
        "#{head}</TEI>"
      end

      def text_at(doc, xpath)
        node = doc.at_xpath(xpath, NS)
        node && squish(node.text)
      end

      def squish(text) = text.to_s.gsub(/\s+/, " ").strip

      def edition(doc)
        bibl = doc.at_xpath("//t:sourceDesc//t:listBibl/t:biblStruct", NS) or return {}
        imprint = bibl.at_xpath(".//t:monogr/t:imprint", NS)
        {
          "title" => text_or_nil(bibl.at_xpath(".//t:monogr/t:title", NS)),
          "series" => text_or_nil(bibl.at_xpath(".//t:series/t:title", NS)),
          "editors" => bibl.xpath(".//t:monogr/t:editor", NS).map { |e| editor_name(e) }.reject(&:empty?),
          "year" => text_or_nil(imprint&.at_xpath("t:date", NS)),
          "place" => text_or_nil(imprint&.at_xpath("t:pubPlace", NS)),
          "publisher" => text_or_nil(imprint&.at_xpath("t:publisher", NS)),
          "zotero" => bibl["corresp"]
        }.reject { |_, value| value.nil? || value == [] }
      end

      def editor_name(node)
        parts = [node.at_xpath("t:forename", NS), node.at_xpath("t:surname", NS)].compact.map { |n| squish(n.text) }
        parts.empty? ? squish(node.text) : parts.join(" ")
      end

      def etext(doc)
        bibl = doc.at_xpath("//t:sourceDesc//t:listBibl/t:bibl[@type='digitalIntermediary']", NS) or return nil
        squish(bibl.at_xpath("t:title", NS)&.text)
      end

      def availability(doc)
        node = doc.at_xpath("//t:publicationStmt/t:availability", NS)
        { status: node&.[]("status"), licence: text_or_nil(node&.at_xpath("t:licence", NS)),
          display_marker: node&.at_xpath("t:ab[@type='display']", NS)&.[]("n") }
      end

      def genre_labels(doc, parent:)
        doc.xpath("//t:classDecl//t:category", NS).select { |c| (c["ana"] == "parent") == parent }.filter_map do |c|
          text_or_nil(c.at_xpath("t:gloss[@xml:lang='de']", NS))
        end
      end

      def text_or_nil(node)
        return nil if node.nil?

        text = squish(node.text)
        text.empty? ? nil : text
      end

      # The streaming walk (class note): the open containers ([@n,
      # ordinal] with a per-name child counter each), the current page and
      # column, the open <l> elements (counted or transparent) and the
      # unit being filled.
      class BodyState
        ELEMENT = Nokogiri::XML::Reader::TYPE_ELEMENT
        END_ELEMENT = Nokogiri::XML::Reader::TYPE_END_ELEMENT
        TEXTS = [Nokogiri::XML::Reader::TYPE_TEXT, Nokogiri::XML::Reader::TYPE_CDATA].freeze

        def initialize(token, &emit)
          @token = token
          @emit = emit
          @in_body = false
          @containers = []
          @children = [Hash.new(0)]
          @page = nil
          @column = nil
          @lines = []
          @head_depth = 0
          @unit = nil
          @leaf = nil
          @counts = Hash.new(0)
        end

        def visit(node)
          name = node.local_name
          case node.node_type
          when ELEMENT then start(node, name)
          when END_ELEMENT then finish_element(name)
          else text(node) if TEXTS.include?(node.node_type)
          end
        end

        def finish
          flush
          Census.new(bare_text: @counts[:bare], gaps: @counts[:gaps], loose_units: @counts[:loose],
                     words: @counts[:words], lemmatized: @counts[:lemmatized])
        end

        private

        def start(node, name)
          return @in_body = true if name == "body"
          return unless @in_body

          empty = node.empty_element?
          case name
          when "div", "lg" then open_container(node, name) unless empty
          when "l" then start_line(node) unless empty
          when "lb" then start_prose_line(node)
          when "pb" then turn_page(node)
          when "cb" then @column = node.attribute("n") || @column
          when "head", "note" then open_block(name) unless empty
          when "w", "pc" then start_leaf(node, name, empty)
          when "gap" then gap
          end
        end

        def finish_element(name)
          return unless @in_body

          case name
          when "body" then @in_body = false
          when "l" then finish_line
          when "w", "pc" then finish_leaf
          when "head", "note" then close_block(name)
          when "p" then flush unless in_verse?
          when "div", "lg" then close_container
          end
        end

        def text(node)
          return unless @in_body

          if @leaf
            @leaf[:form] << node.value
          elsif !node.value.strip.empty?
            piece(node.value.strip, nil)
            @counts[:bare] += 1
          end
        end

        def open_container(node, name)
          flush unless in_verse?
          ordinal = (@children.last[name] += 1)
          @containers.push([node.attribute("n"), ordinal])
          @children.push(Hash.new(0))
        end

        def close_container
          flush unless in_verse?
          @containers.pop
          @children.pop
        end

        def turn_page(node)
          @page = node.attribute("n") || @page
          @column = nil
        end

        # A numbered <l> is a unit; an unnumbered one is transparent.
        def start_line(node)
          n = node.attribute("n")
          return @lines.push(false) if n.nil?

          flush unless in_verse?
          @lines.push(true)
          open_unit(:verse, n) if @lines.count(true) == 1
        end

        def finish_line
          counted = @lines.pop
          flush if counted && !in_verse?
        end

        def in_verse? = @lines.include?(true)

        def start_prose_line(node)
          return if in_verse?

          flush
          open_unit(:line, node.attribute("n"))
        end

        def open_block(name)
          @head_depth += 1 if name == "head"
          return if in_verse?

          flush
          open_unit(name.to_sym, nil)
        end

        def close_block(name)
          @head_depth -= 1 if name == "head"
          flush unless in_verse?
        end

        def start_leaf(node, name, empty)
          attrs = {}
          node.attributes.each { |key, value| attrs[key] = value }
          @leaf = { name: name, attrs: attrs, form: +"" }
          finish_leaf if empty
        end

        def finish_leaf
          leaf = @leaf or return
          @leaf = nil
          form = leaf[:form].strip
          if leaf[:name] == "w"
            ensure_unit
            @counts[:words] += 1
            @counts[:lemmatized] += 1 if leaf[:attrs].key?("lemmaRef")
            @unit[:tokens] << @token.call(leaf[:attrs], form)
          end
          piece(form, leaf[:attrs]["join"]) unless form.empty?
        end

        def gap
          @counts[:gaps] += 1
          piece(GAP_TEXT, nil)
        end

        def piece(text, join)
          ensure_unit
          @unit[:pieces] << [text, join]
        end

        def ensure_unit
          return if @unit

          @counts[:loose] += 1
          open_unit(:loose, nil)
        end

        def open_unit(kind, number)
          @unit = { kind: kind, n: number, head: @head_depth.positive?, page: @page, column: @column,
                    containers: @containers.map(&:dup), pieces: [], tokens: [] }
        end

        def flush
          unit = @unit or return
          @unit = nil
          text = render(unit[:pieces])
          return if text.empty?

          @emit.call(Unit.new(kind: unit[:kind], n: unit[:n], head: unit[:head], page: unit[:page],
                              column: unit[:column], containers: unit[:containers], text: text,
                              tokens: unit[:tokens]))
        end

        def render(pieces)
          out = +""
          glue = true
          pieces.each do |text, join|
            out << " " unless glue || JOINS_LEFT.include?(join)
            out << text
            glue = JOINS_RIGHT.include?(join)
          end
          out.strip
        end
      end
      private_constant :BodyState
    end
  end
end
