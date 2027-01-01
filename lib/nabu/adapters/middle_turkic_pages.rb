# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The two HTML shapes the Uppsala database of Middle Turkic serves, read
    # into plain values: MiddleTurkicPages.fragment (one transcription
    # fragment, /mstranscript?…) and MiddleTurkicPages.description (the
    # Description tab of a manuscript page, /manuscripts/<set>/<shelfmark>).
    # Both are the site's own rendering of its EpiDoc files; nothing here
    # cleans the edition's text — the editorial signs (⸢ ⸣, { }, [ ], < >,
    # the verse numbers [n]) ride as rendered.
    module MiddleTurkicPages
      # The answer the site gives for a book or chapter it has no
      # transcription of (upstream's wording, verbatim).
      UNAVAILABLE = "Transcription Is Not Available!"

      Line = Data.define(:number, :text)
      Page = Data.define(:folio, :lines, :notes)
      Fragment = Data.define(:heading, :pages, :available)

      # A manuscript page's facts: the Description tab's label => value
      # pairs (each value a list of its <br>-separated segments), the
      # summary, the ISO 639-3 code behind the Language label, msnav (the
      # site's own set name, the msNav query value) and the Transcription
      # tab's book selector as [[book, chapter count], …] in upstream's
      # order.
      Description = Data.define(:fields, :summary, :iso, :msnav, :books) do
        def field(label) = fields.fetch(label, []).join("; ")
        def segments(label) = fields.fetch(label, [])
      end

      module_function

      def html(text) = Nokogiri::HTML(text.to_s, nil, "UTF-8")

      # +carry_folio+: the folio the previous fragment of the same
      # manuscript ended on — a chapter that opens mid-page prints no folio
      # heading, its first lines continue that page.
      def fragment(text, carry_folio: nil)
        doc = html(text)
        container = doc.at_css("div.container")
        return Fragment.new(heading: nil, pages: [], available: false) if container.nil?

        walker = FragmentWalker.new(carry_folio)
        walker.walk(container)
        Fragment.new(heading: walker.heading, pages: walker.pages, available: !walker.pages.empty?)
      end

      def unavailable?(text) = text.to_s.include?(UNAVAILABLE) && !text.to_s.include?("index pr-2")

      def description(text)
        doc = html(text)
        pane = doc.at_css("div#description")
        fields = {}
        pane&.css("dt")&.each do |dt|
          dd = dt.next_element
          next unless dd&.name == "dd"

          fields[squeeze(dt.text)] = segments_of(dd)
        end
        Description.new(fields: fields, summary: squeeze(doc.at_css(".jumbotron-text")&.text),
                        iso: language_iso(pane), msnav: doc.at_css("#msTranscriptContent")&.[]("data-msnav"),
                        books: books_of(doc))
      end

      def squeeze(text) = text.to_s.gsub(/[[:space:]]+/, " ").strip

      # A dd's <br>-separated segments, whitespace squeezed; a block-level
      # value (<p> paragraphs) keeps each paragraph as a segment.
      def segments_of(node)
        paragraphs = node.css("p")
        parts = if paragraphs.empty?
                  node.inner_html.split(%r{<br\s*/?>}i).map { |part| html("<div>#{part}</div>").text }
                else
                  paragraphs.map(&:text)
                end
        parts.map { |part| squeeze(part) }.reject(&:empty?)
      end

      def language_iso(pane)
        return nil unless pane

        label = pane.css("dt").find { |dt| squeeze(dt.text) == "Language" } or return nil
        label.next_element&.at_css("a[title]")&.[]("title")
      end

      def books_of(doc)
        selector = doc.at_css("select#trc-bookSelector") or return []
        selector.css("option").map { |option| [option["value"].to_s, option["data-chapternum"].to_i] }
      end

      # Walks a fragment's container in document order. The rendered
      # markup nests loosely (a folio heading <h5> sometimes stays open over
      # the rows that follow it), so the walk reads order, never nesting: a
      # folio <h5> opens a page, an index cell "(n)" opens a line, every
      # text node joins the open line, each row of an inner (boxed) table is
      # a line of its own with its cells joined by " | ". A footnote marker
      # (<sup><abbr title=…>) is left out of the line and its note kept.
      class FragmentWalker
        # The edge mark of a right-to-left run (a control character no
        # edition text carries); removed before a line is kept.
        EDGE = "\u0001"

        attr_reader :heading, :pages

        def initialize(carry_folio)
          @folio = carry_folio
          @pages = []
          @heading = nil
          @page = nil
          @line = nil
        end

        def walk(node)
          node.children.each { |child| visit(child) }
          close_page
        end

        private

        def visit(node)
          if node.text?
            append(node.text)
          elsif node.element?
            visit_element(node)
          end
        end

        def visit_element(node)
          case node.name
          when "h5" then heading_or_folio(node)
          when "td" then cell(node)
          when "tr" then row(node)
          when "sup" then note(node)
          when "br" then append(" ")
          when "script", "style" then nil
          when "span" then embedded(node)
          else
            return if node["class"].to_s.split.include?("accordion")

            node.children.each { |child| visit(child) }
          end
        end

        # A right-to-left run (the Hebrew words, <span style="unicode-bidi:
        # embed">) is a word of its own: the rendering sometimes butts it
        # against the transcription ("ושם.</span>Da"), so its edges are
        # marked and read as a space wherever a letter or a stop meets a
        # letter across them — never inside the editorial brackets.
        def embedded(node)
          bidi = node["style"].to_s.include?("unicode-bidi")
          append(EDGE) if bidi
          node.children.each { |child| visit(child) }
          append(EDGE) if bidi
        end

        def heading_or_folio(node)
          if node["class"].to_s.split.include?("mb-3")
            @heading = MiddleTurkicPages.squeeze(node.text)
            return
          end
          folio = MiddleTurkicPages.squeeze(node.children.select(&:text?).map(&:text).join)
          unless folio.empty?
            close_page
            @folio = folio
          end
          node.element_children.each { |child| visit(child) }
        end

        def cell(node)
          classes = node["class"].to_s.split
          if classes.include?("index")
            open_line(MiddleTurkicPages.squeeze(node.text).delete("()"))
          elsif inner_table_cell?(node)
            append(" | ") unless @line.nil? || @line[:text].strip.empty?
            node.children.each { |child| visit(child) }
          else
            node.children.each { |child| visit(child) }
          end
        end

        def row(node)
          open_line(nil) if inner_table_cell?(node)
          node.children.each { |child| visit(child) }
        end

        def inner_table_cell?(node)
          node.ancestors("table").any? do |table|
            table["class"].to_s.include?("table-bordered")
          end
        end

        def note(node)
          node.css("abbr[title]").each do |abbr|
            text = MiddleTurkicPages.squeeze(MiddleTurkicPages.html("<div>#{abbr['title']}</div>").text)
            next if text.empty?

            ensure_page
            number = @line&.fetch(:number)
            @page[:notes] << (number ? "(#{number}) #{text}" : text)
          end
        end

        def ensure_page
          return if @page

          @page = { folio: @folio, lines: [], notes: [] }
        end

        def open_line(number)
          ensure_page
          close_line
          @line = { number: number.to_s.empty? ? nil : number, text: +"" }
        end

        def append(text)
          return if @line.nil?

          @line[:text] << text
        end

        def close_line
          return if @line.nil?

          text = MiddleTurkicPages.squeeze(@line[:text].gsub(/(?<=[\p{L}\p{M}.,;:׃])#{EDGE}+(?=\p{L})/o, " ")
                                                       .delete(EDGE))
          @page[:lines] << Line.new(number: @line[:number], text: text) unless text.empty?
          @line = nil
        end

        def close_page
          return if @page.nil?

          close_line
          unless @page[:lines].empty?
            @pages << Page.new(folio: @page[:folio], lines: @page[:lines], notes: @page[:notes])
          end
          @page = nil
        end
      end
    end
  end
end
