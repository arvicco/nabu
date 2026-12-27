# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The cao-html parser family: one diplomatic edition page of the Corpus
    # dell'antico occitano (www.rialto.unina.it/cao/diplomatiche/<slug>/) —
    # a WordPress page whose text block lists the manuscript column by
    # column: a <p> carrying the column's label ("47vA", "12r", "iii") and an
    # <ol start="n"> of its written lines, one <li> a line (a line the scribe
    # added in the margin rides the same <li> after a <br>, labelled by a
    # <span class="versiSpeciali"> "26a"). The editors' reference to the
    # poem that begins — "BnVent 70.43 (C 132)", author abbreviation, BdT
    # number, the manuscript's own item number — stands in a grey span
    # (class "autoreGrigi", or an inline grey colour on older pages) inside
    # the line or the label where the editors placed it.
    #
    # The page carries the text block several times (notes off, notes on, a
    # side column); the FIRST block is read and the rest never touched —
    # the slice ends at the next switcher panel or the page footer, so no
    # DOM is ever built over the whole 9 MB page.
    #
    # Column = the unit returned. Its lines are kept verbatim (in reading
    # order, with their numbers); its text is those lines joined into one
    # reading: a line ending in "-" (the editors' mark of a word divided at
    # the line end) joins the next line's first word without the hyphen,
    # any other line joins with a space. The grey references and the
    # marginal-line labels are not text. Everything else is as the editors
    # transcribe: abbreviations expanded in parentheses (q(ue), (et)), the
    # punctus as "·", lacunae "<...>", "#" where they mark it.
    class CaoHtmlParser
      Column = Data.define(:label, :lines, :text, :items, :remarks)
      Page = Data.define(:heading, :editors, :release, :columns)

      LABEL = /\A(?:\d+[rv]?[A-Da-d]?|[ivxlc]+)\z/i
      GREY = "span[class~='autoreGrigi'], span[style*='808080']"
      MARGIN = "versiSpeciali"
      TEXT_START = "componimentoTesto"
      TEXT_ENDS = %w[oxel_switcher__content collegamentiFooter].freeze
      HEADER_BLOCK = %r{<div[^>]*class="ct-text-block[^"]*"[^>]*>(.*?)</div>}m
      private_constant :LABEL, :GREY, :MARGIN, :TEXT_START, :TEXT_ENDS, :HEADER_BLOCK

      def page(html, name:)
        start = html.index(TEXT_START) or raise Nabu::ParseError, "#{name}: no text block (#{TEXT_START})"
        Page.new(**header(html[0, start]), columns: columns(text_block(html, start), name))
      end

      # The edition's own reference "FqMars 155.10 (C 4)" → its parts.
      def self.item(raw)
        raw = raw.delete("♪").gsub(/\s+/, " ").strip
        match = raw.match(/\A(?<head>.*)\((?<witness>[^()]+)\)[^()]*\z/)
        head = match ? match[:head].strip : raw
        {
          "raw" => raw, "witness" => match&.[](:witness)&.strip,
          "bdt" => head.scan(/\b\d+\.(?:\d+|[IVX]+)[a-z]?\b/),
          "author" => head[/\A\D*?(?=\s*\d|\z)/]&.strip&.then { |author| author.empty? ? nil : author }
        }.compact
      end

      private

      # The heading blocks above the text: the edition's title with the
      # manuscript's shelfmark, "a cura di …", the release ("CAO 2024").
      def header(head)
        blocks = head.scan(HEADER_BLOCK).map { |(inner)| squeeze(Nokogiri::HTML.fragment(inner).text) }
        {
          heading: blocks.find { |block| block.start_with?("Edizione diplomatica") },
          editors: blocks.find { |block| block.start_with?("a cura di") }&.delete_prefix("a cura di")&.strip,
          release: blocks.find { |block| block.match?(/\ACAO \d{4}\z/) }
        }
      end

      def text_block(html, start)
        ends = TEXT_ENDS.filter_map { |marker| html.index(marker, start) }
        html[start...(ends.min || html.size)]
      end

      def columns(block, name)
        doc = Nokogiri::HTML("<html><body><div>#{block.sub(/\A[^>]*>/, '')}</div></body></html>")
        out = []
        current = nil
        refs = references(doc)
        doc.xpath("//p | //li").each do |node|
          if node.name == "p"
            label, rest = paragraph(node, refs.fetch(node, []))
            if label
              current = new_column(label)
              out << current
            end
            current ||= (out << new_column("0")).last
            current[:items].concat(rest[:items])
            current[:remarks] << rest[:remark] if rest[:remark]
          else
            current ||= (out << new_column("0")).last
            line(node, current, refs.fetch(node, []))
          end
        end
        raise Nabu::ParseError, "#{name}: no transcribed lines" if out.none? { |column| column[:lines].any? }

        out.select { |column| column[:lines].any? }.map { |column| finish(column) }
      end

      # { <li>/<p> node => [item, …] } — every grey reference read once and
      # taken out of the tree, so the lines carry text only.
      def references(doc)
        doc.css(GREY).each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |span, out|
          owner = span.ancestors.find { |node| %w[li p].include?(node.name) }
          out[owner] << self.class.item(span.text) if owner
          span.remove
        end
      end

      def new_column(label) = { label: label, lines: [], items: [], remarks: [], next_n: 1 }

      # [label or nil, { items:, remark: }] of a <p>: its grey references
      # come out first; what is left is the column's label when it has a
      # label's shape, else the editors' remark ("(rigata ma bianca)").
      def paragraph(node, items)
        text = squeeze(node.text)
        label = text[/\A\S+/]
        if label&.match?(LABEL)
          [label, { items: items, remark: nil }]
        else
          [nil, { items: items, remark: (text unless text.empty? || text == ".") }]
        end
      end

      def line(node, column, items)
        if node.previous_element.nil?
          start = node.parent&.[]("start").to_s
          column[:next_n] = start.match?(/\A\d+\z/) ? Integer(start, 10) : 1
        end
        column[:items].concat(items)
        here = column[:next_n]
        sublines(node).each_with_index do |(margin, text), index|
          n = if index.zero? then here.to_s
              else margin || "#{here}+#{index}"
              end
          column[:lines] << [n, text] unless text.empty?
        end
        column[:next_n] += 1
      end

      # The <li>'s parts split at <br>: [[margin label or nil, text], …].
      def sublines(node)
        parts = [[nil, +""]]
        node.children.each { |child| collect(child, parts) }
        parts.map { |margin, text| [margin, squeeze(text)] }
      end

      def collect(child, parts)
        if child.element? && child.name == "br"
          parts << [nil, +""]
        elsif child.element? && child.name == "span" && child["class"].to_s.split.include?(MARGIN)
          parts.last[0] = squeeze(child.text)
        elsif child.element?
          child.children.each { |grandchild| collect(grandchild, parts) }
        else
          parts.last[1] << child.text
        end
      end

      def finish(column)
        Column.new(label: column[:label], lines: column[:lines], text: reading(column[:lines].map(&:last)),
                   items: column[:items], remarks: column[:remarks])
      end

      # The lines joined into one reading: a hyphen-final line runs into the
      # next one, any other line is followed by a space.
      def reading(lines)
        lines.each_with_object(+"") do |text, out|
          if out.end_with?("-")
            out.chop!
          elsif !out.empty?
            out << " "
          end
          out << text
        end
      end

      def squeeze(value)
        Normalize.nfc(value.to_s.tr(" ", " ").gsub(/\s+/, " ").strip)
      end
    end
  end
end
