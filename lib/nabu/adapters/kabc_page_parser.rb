# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # One content page of the Dongguk University Buddhist archive
    # (kabc.dongguk.edu/content/view), as it serves the Korean Buddhist
    # collected works: the text rendered from the edition's XML in the
    # print-board view, every printed line opened by its line id
    # (004_0513_a_20L = vol. 4, p. 513, column a, line 20).
    #
    # == What the page carries, and where each piece goes
    #
    # - div.xsl_body — the text. Headings are divs tagged 제목 with a level
    #   (1–5) and a heading number (data-xsl-titnum, 001T…); the number is
    #   the page's own division id and becomes the passage citation. The
    #   title headings (levels 1–2) carry no number: they and the byline
    #   (편저자) make the front division, cited "head". A heading's own text
    #   is the passage's `heading` annotation, never passage text; the
    #   nearest heading above it is `within`.
    # - Paragraph divs (xsl_para) hold the text, and some text stands bare
    #   after a heading. A paragraph is cut in two where it crosses a column
    #   (one dl per column); the second half is the first div of its column
    #   and joins the first without a gap. Any other paragraph start is a
    #   space.
    # - Spaces inside the text are the edition's phrase breaks and are
    #   kept; newlines and tabs are the page's own formatting and go. A
    #   verse-line break (br tagged br) is a space; a print-line break
    #   (br data-line-br) is nothing.
    # - span 원주 — the original's interlinear small-print notes: out of the
    #   text, into `notes` (the CBETA reader's convention for inline notes).
    # - span 각주 — the editors' apparatus mark "1)": out of the text; the
    #   entry it points to (div.jusok__list, by its junum) rides `apparatus`.
    #   The apparatus block the page also prints inline at the foot of a
    #   column (span.desc-jusok-ref-bj) is the same entries again and is
    #   dropped.
    # - span 저본정보 — the base print's leaf number (第一張): `leaves`.
    # - span 파자 — a character outside Unicode described by its parts,
    #   ((火+蔑)): kept in the text as the page writes it, whitespace gone.
    # - The line ids give each division `first_line` and `last_line`.
    #
    # +splits+ ({ line id => Split }) opens a new division at a line where
    # upstream runs two divisions into one paragraph (the Kyunyŏ-jŏn's
    # eleventh song runs into the narration of its part).
    class KabcPageParser
      Split = Data.define(:citation, :resumes)

      # One division of the page, as read: its citation (the heading number),
      # heading, enclosing heading, text and the pieces kept beside it.
      Division = Data.define(:citation, :heading, :within, :text, :first_line, :last_line,
                             :notes, :apparatus, :leaves)

      Page = Data.define(:title, :divisions, :first_line, :last_line)

      # A division while it is being read.
      Builder = Struct.new(:citation, :heading, :within, :level, :text, :first_line, :last_line,
                           :notes, :apparatus, :leaves) do
        def append(str) = text << str

        def line!(id)
          self.first_line ||= id
          self.last_line = id
        end

        def to_division
          Division.new(citation: citation, heading: heading, within: within,
                       text: text.gsub(/[[:space:]]+/, " ").strip, first_line: first_line,
                       last_line: last_line, notes: notes, apparatus: apparatus, leaves: leaves)
        end
      end

      FORMATTING = /[\r\n\t]/

      def parse(path, splits: {})
        html = Nokogiri::HTML(SourceRead.utf8_file(path, label: "kabc-bj page"), nil, "UTF-8")
        body = html.at_css("div.xsl_body")
        raise Nabu::ParseError, "#{path}: no text block (div.xsl_body) on the page" unless body

        @path = path
        @splits = splits
        @entries = apparatus_entries(html)
        @builders = [new_builder("head", nil, nil, 0)]
        @headings = {}
        @lines = []
        walk(body)
        Page.new(title: page_title(html), divisions: @builders.map(&:to_division),
                 first_line: @lines.first, last_line: @lines.last)
      end

      private

      def current = @builders.last

      def new_builder(citation, heading, within, level)
        Builder.new(citation, heading, within, level, +"", nil, nil, [], [], [])
      end

      # The work's title as the page's title section gives it in characters:
      # the parenthesised form of "대화엄…균여전 병서(大華嚴…均如傳 幷序) / …".
      def page_title(html)
        h2 = html.at_css("div.tit__section h2")&.text.to_s.gsub(/[[:space:]]+/, " ").strip
        h2[/\(([^()]*\p{Han}[^()]*)\)/, 1] || h2.split(" / ").first
      end

      def apparatus_entries(html)
        html.css("div.jusok__list li[data-jusok-desc-junum]").to_h do |item|
          [item["data-jusok-desc-junum"], item.at_css("span.desc").text.gsub(/[[:space:]]+/, " ").strip]
        end
      end

      def walk(node)
        node.children.each { |child| visit(child) }
      end

      def visit(node)
        if node.text?
          current.append(node.text.gsub(FORMATTING, "")) unless @in_heading
        elsif node.element?
          visit_element(node)
        end
      end

      def visit_element(node)
        case node.name
        when "span" then visit_span(node)
        when "br" then current.append(" ") if node["data-xsl-tag"] == "br" && !@in_heading
        when "div" then visit_div(node)
        when "button", "script", "style" then nil
        else walk(node)
        end
      end

      def visit_span(node)
        classes = node["class"].to_s.split
        return if classes.include?("btns") || classes.include?("desc-jusok-ref-bj") || node.key?("data-indent")

        case [node["data-xsl-tag"], node["data-jusok-type"]]
        in ["line", _] then line!(node.text.strip)
        in [_, "각주"] then current.apparatus << apparatus_entry(node["data-jusok-junum"])
        in [_, "원주"] then current.notes << node.text.gsub(/[[:space:]]+/, "")
        in ["저본정보", _] then current.leaves << node.text.strip
        in ["파자", _] then current.append(node.text.gsub(/[[:space:]]+/, "")) unless @in_heading
        else walk(node)
        end
      end

      def visit_div(node)
        if node["data-xsl-tag"] == "제목"
          heading!(node)
        else
          paragraph_start!(node) if node["class"].to_s.split.include?("xsl_para")
          walk(node)
        end
      end

      # A paragraph that is the first div of its column continues the one
      # the previous column ended with; any other starts after a space.
      def paragraph_start!(node)
        first_div = node.parent&.element_children&.find { |child| child.name == "div" }
        current.append(" ") unless first_div.equal?(node)
      end

      def heading!(node)
        level = Integer(node["data-xsl-level"], 10)
        titnum = node["data-xsl-titnum"].to_s.strip
        text = heading_text(node)
        if titnum.empty?
          current.heading = text
        else
          within = @headings.select { |other, _| other < level }.max_by(&:first)&.last
          @headings.reject! { |other, _| other >= level }
          @headings[level] = text
          @builders << new_builder(titnum, text, within, level)
        end
        @in_heading = true
        walk(node)
      ensure
        @in_heading = false
      end

      # The heading's own words: its text without the line ids, the leaf
      # numbers, the apparatus marks and the interlinear notes.
      def heading_text(node)
        node.xpath(".//text()").reject do |text_node|
          text_node.ancestors.any? do |ancestor|
            ancestor.name == "span" && (%w[line 저본정보].include?(ancestor["data-xsl-tag"]) ||
                                        ancestor.key?("data-jusok-type"))
          end
        end.map(&:text).join.gsub(/[[:space:]]+/, "")
      end

      def line!(id)
        @lines << id
        if (split = @splits[id])
          resumed = @builders.find { |builder| builder.citation == split.resumes } or
            raise Nabu::ParseError, "#{@path}: split at #{id} resumes #{split.resumes}, not a heading on the page"
          @builders << new_builder(split.citation, resumed.heading, resumed.within, resumed.level)
        end
        current.line!(id)
      end

      def apparatus_entry(junum)
        @entries.fetch(junum) do
          raise Nabu::ParseError, "#{@path}: apparatus mark #{junum} has no entry in the page's list"
        end
      end
    end
  end
end
