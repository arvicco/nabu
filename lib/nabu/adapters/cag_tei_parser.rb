# frozen_string_literal: true

require "nokogiri"

require_relative "source_read"
require_relative "../normalize"

module Nabu
  module Adapters
    # The cag-tei parser family: one CAG-TEI file (the Commentaria in
    # Aristotelem Graeca in TEI P5, Nagoya University / Humanitext) read as
    # the printed LINES of the Berlin edition, each citable by its CAG page
    # and line — the way the CAG is cited (in APr. 17.4) and the way the
    # files declare it (refsDecl n="page-line": the lb with @n after the pb
    # with @n).
    #
    # The files reach 11 MB (Simplicius in Physica), so the body is walked
    # with Nokogiri's streaming Reader over the file's bytes (read through
    # SourceRead), never a DOM; the small teiHeader alone is parsed whole.
    #
    # == What a line carries
    #
    # - text: the printed words between one lb and the next. Words
    #   hyphenated across a line end are already joined upstream (the lb
    #   stands at the next word boundary), so a line holds whole words.
    #   choice/sic/corr: the printed form (sic) is the text — canonical
    #   means the page — and the editors' correction rides "corrections"
    #   ({"sic", "corr"}).
    # - key: "<page>.<line>" from pb/@n and lb/@n. A line the edition does
    #   not count (an lb without @n: a title, a centred last line, the
    #   labels of a diagram) is keyed after the counted line before it with
    #   a letter — 330.0a, 1.3a; a repeat of a counted number on one page
    #   takes the next free letter, never a collision.
    # - apparatus: the note[@type='apparatus'] entries standing in the line
    #   (upstream attaches each entry at the end of the first line it
    #   cites), each {"n" => the printed line reference, "text" => entry}.
    # - page_footnotes: note[@type='footnote'] — entries upstream could not
    #   attach to a line, left at the page end — on the page's last line.
    # - bekker: the Bekker references (a list) — the one printed before a lemma (a division-
    #   level milestone standing before the lemma's first lb, given to that
    #   line) or inside the running text of the Rhetoric commentaries
    #   (milestone with @rend, on its own line); a misprinted reference is
    #   read from choice/corr.
    # - older_editions: milestone[@type='alt-edition'] — the margin's
    #   references to the Aldine and the other older editions, each
    #   {"ed", "unit", "n"} (+ "cert" where upstream marks it low).
    # - lemma: true inside quote[@type='lemma'] (the words of Aristotle the
    #   commentary takes up); head: true in head / ab[@type='head'];
    #   scholium: true in note[@type='scholium'] (a scholion printed below
    #   the text, whose lines the edition counts).
    # - ref: the CTS citation of the enclosing textpart divisions
    #   ("chapter.lemma", e.g. "3.12"), upstream's own CTS scheme — those
    #   numbers may shift between upstream versions; page and line do not.
    # - aristotle_chapter / topic: milestone[@unit='aristotle-chapter'] and
    #   [@unit='topic'] where they stand.
    #
    # Left out of the text by rule: figure (diagrams and tables — upstream:
    # "not body text", their rows never numbered as lines) and the notes
    # above, which ride annotations. A line whose text is empty is counted
    # (Result#empty_lines) and its annotations move on to the next line.
    class CagTeiParser
      TEI = "http://www.tei-c.org/ns/1.0"

      Header = Data.define(:urn, :language, :title, :edition, :collation, :licence, :editorial)
      Line = Data.define(:key, :page, :n, :text, :annotations)
      Result = Data.define(:header, :lines, :empty_lines)

      ELEMENT = Nokogiri::XML::Reader::TYPE_ELEMENT
      END_ELEMENT = Nokogiri::XML::Reader::TYPE_END_ELEMENT
      TEXT_TYPES = [Nokogiri::XML::Reader::TYPE_TEXT, Nokogiri::XML::Reader::TYPE_SIGNIFICANT_WHITESPACE,
                    Nokogiri::XML::Reader::TYPE_WHITESPACE, Nokogiri::XML::Reader::TYPE_CDATA].freeze
      FLAGS = %w[lemma head scholium].freeze
      # Line-scoped annotations that never move on with an empty line.
      STRUCTURAL = (FLAGS + ["ref"]).freeze

      def parse(path)
        xml = SourceRead.utf8_file(path, label: "cag-tei")
        reset_state
        Nokogiri::XML::Reader(xml, path).each do |node|
          case node.node_type
          when ELEMENT then open_element(node)
          when END_ELEMENT then close_element(node)
          when *TEXT_TYPES then text(node.value)
          end
        end
        finish_line
        settle_trailing
        raise Nabu::ParseError, "#{path}: no teiHeader" unless @header
        raise Nabu::ParseError, "#{path}: no edition div" unless @edition

        header = @header.with(urn: @edition[0], language: @edition[1])
        Result.new(header: header, lines: @lines, empty_lines: @empty)
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{path}: #{e.message}"
      end

      private

      def reset_state
        @header = nil
        @edition = nil
        @lines = []
        @empty = 0
        @skip = nil          # [name, depth] of a subtree left out (header, figure)
        @capture = nil       # a note or a corr read aside: {kind:, name:, depth:, buffer:, …}
        @in_body = false
        @divs = []           # [[n, depth], …] of the open textpart divs
        @flags = []          # [[flag, depth], …]
        @sic_depth = nil
        @sic_text = nil      # the printed form of the last misprint, for its correction
        @page = nil
        @line = nil
        @last_n = {}         # page => the last counted line number seen
        @keys = {}           # the uniqueness ledger of line keys
        @pending = {}        # annotations waiting for the next lb
        @open_structure = false
      end

      def open_element(node)
        name = node.local_name
        # A Bekker reference printed beside a diagram (one, in Stephanus
        # in Rhet.) still belongs to the text's line.
        if @skip
          bekker(node.attribute("n"), pending: false) if @skip.first == "figure" && name == "milestone" &&
                                                         node.attribute("unit") == "bekker"
          return
        end

        if @capture
          capture_milestone(node) if name == "milestone"
          return
        end

        case name
        when "teiHeader" then read_header(node)
        when "body" then @in_body = true
        when "figure" then skip!(node)
        when "div" then open_div(node)
        when "quote" then open_flag(node, "lemma") if node.attribute("type") == "lemma"
        when "head" then open_flag(node, "head")
        when "ab" then open_flag(node, "head") if node.attribute("type") == "head"
        when "note" then open_note(node)
        when "sic" then open_sic(node)
        when "corr" then capture!(node, kind: "corr")
        when "pb" then @page = node.attribute("n") if @in_body
        when "lb" then open_line(node) if @in_body
        when "milestone" then milestone(node) if @in_body
        end
      end

      def close_element(node)
        name = node.local_name
        if @skip
          @skip = nil if @skip == [name, node.depth]
          return
        end
        if @capture
          close_capture if @capture[:name] == name && @capture[:depth] == node.depth
          return
        end

        case name
        when "div" then @divs.pop if @divs.last&.last == node.depth
        when "quote", "head", "ab", "note" then @flags.pop if @flags.last&.last == node.depth
        when "sic" then @sic_depth = nil if @sic_depth == node.depth
        end
      end

      def skip!(node)
        @skip = [node.local_name, node.depth] unless node.empty_element?
      end

      def text(value)
        return if @skip
        return @capture[:buffer] << value if @capture
        return unless @in_body

        @sic_text << value if @sic_depth
        if @line
          @line[:buffer] << value
        elsif !value.strip.empty?
          raise Nabu::ParseError, "text before the first line of the body: #{value.strip[0, 60].inspect}"
        end
      end

      # == Structure

      def open_div(node)
        if node.attribute("type") == "edition"
          @edition = [node.attribute("n"), node.attribute("xml:lang") || node.lang]
          return
        end
        @open_structure = true
        @divs << [node.attribute("n"), node.depth] if node.attribute("type") == "textpart" && !node.empty_element?
      end

      def open_sic(node)
        return if node.empty_element?

        @sic_depth = node.depth
        @sic_text = +""
      end

      def open_flag(node, flag)
        @open_structure = true if flag == "lemma"
        @flags << [flag, node.depth] unless node.empty_element?
      end

      def open_note(node)
        if node.attribute("type") == "scholium"
          open_flag(node, "scholium")
        else
          # apparatus, footnote and any other note: read aside.
          capture!(node, kind: node.attribute("type"), number: node.attribute("n"))
        end
      end

      def capture!(node, kind:, number: nil)
        return if node.empty_element?

        @capture = { kind: kind, name: node.local_name, depth: node.depth, buffer: +"", n: number, milestones: [] }
      end

      # A Bekker milestone inside corr is the corrected reference.
      def capture_milestone(node)
        return unless @capture[:kind] == "corr" && node.attribute("unit") == "bekker"

        @capture[:milestones] << node.attribute("n")
      end

      def close_capture
        capture = @capture
        @capture = nil
        value = squeeze(capture[:buffer])
        capture[:milestones].each { |n| bekker(n, pending: @open_structure) }
        return if value.empty?

        case capture[:kind]
        when "apparatus" then list("apparatus", { "n" => capture[:n], "text" => value }.compact)
        when "footnote" then list("page_footnotes", value)
        when "corr"
          list("corrections", { "sic" => @sic_text && squeeze(@sic_text), "corr" => value }.compact)
          @sic_text = nil
        else list("notes", { "type" => capture[:kind], "text" => value }.compact)
        end
      end

      # == Milestones

      def milestone(node)
        return if @sic_depth # the misprinted reference; its corr carries the right one

        unit = node.attribute("unit")
        if node.attribute("type") == "alt-edition"
          list("older_editions", { "ed" => node.attribute("ed"), "unit" => unit, "n" => node.attribute("n"),
                                   "cert" => node.attribute("cert") }.compact)
        elsif unit == "bekker"
          bekker(node.attribute("n"), pending: @open_structure && node.attribute("rend").nil?)
        elsif unit == "aristotle-chapter"
          scalar("aristotle_chapter", node.attribute("n"), pending: false)
        elsif unit == "topic"
          scalar("topic", node.attribute("n"), pending: true)
        end
      end

      # Bekker references are a list: the Rhetoric commentaries print two
      # in one line here and there.
      def bekker(value, pending:)
        return if value.nil? || value.empty?

        target = pending || @line.nil? ? @pending : @line[:annotations]
        (target["bekker"] ||= []) << value
      end

      # A division-level milestone (standing before the lb of the line it
      # belongs to) waits for that line; any other lands on the current one.
      def scalar(key, value, pending:)
        return if value.nil? || value.empty?

        if pending || @line.nil?
          @pending[key] = value
        else
          @line[:annotations][key] = value
        end
      end

      def list(key, value)
        target = @line ? @line[:annotations] : @pending
        (target[key] ||= []) << value
      end

      # == Lines

      def open_line(node)
        finish_line
        page = @page or raise Nabu::ParseError, "a line before the first page break"
        n = node.attribute("n")
        annotations = {}
        annotations["ref"] = @divs.map(&:first).join(".") unless @divs.empty?
        FLAGS.each { |flag| annotations[flag] = true if @flags.any? { |entry| entry.first == flag } }
        annotations.merge!(@pending)
        @pending = {}
        @open_structure = false
        @line = { key: line_key(page, n), page: page, n: n, buffer: +"", annotations: annotations }
      end

      def line_key(page, number)
        if number && !number.empty?
          @last_n[page] = number
          free("#{page}.#{number}", lettered: false)
        else
          free("#{page}.#{@last_n.fetch(page, '0')}", lettered: true)
        end
      end

      def free(base, lettered:)
        key = base
        if lettered || @keys.key?(key)
          suffix = +"a"
          suffix = suffix.succ while @keys.key?("#{base}#{suffix}")
          key = "#{base}#{suffix}"
        end
        @keys[key] = true
        key
      end

      def finish_line
        return unless @line

        line = @line
        @line = nil
        text = Nabu::Normalize.nfc(squeeze(line[:buffer]))
        if text.empty?
          @empty += 1
          carry(line[:annotations])
          return
        end
        @lines << Line.new(key: line[:key], page: line[:page], n: line[:n], text: text,
                           annotations: nfc(line[:annotations]))
      end

      # What an empty LAST line carried (an apparatus entry on a closing
      # "ΤΕΛΟΣ" left blank) settles on the last line with text.
      def settle_trailing
        return if @pending.empty? || @lines.empty?

        last = @lines.pop
        merged = last.annotations.dup
        nfc(@pending).each do |key, value|
          merged[key] = value.is_a?(Array) ? Array(merged[key]) + value : (merged[key] || value)
        end
        @pending = {}
        @lines << last.with(annotations: merged)
      end

      # An empty line's apparatus or milestones move on to the next line.
      def carry(annotations)
        annotations.except(*STRUCTURAL).each do |key, value|
          if value.is_a?(Array)
            (@pending[key] ||= []).concat(value)
          else
            @pending[key] ||= value
          end
        end
      end

      def squeeze(value) = value.gsub(/\s+/, " ").strip

      def nfc(value)
        case value
        when String then Nabu::Normalize.nfc(value)
        when Array then value.map { |item| nfc(item) }
        when Hash then value.transform_values { |item| nfc(item) }
        else value
        end
      end

      # == The header (a few KB, parsed whole, then skipped by the walk)

      def read_header(node)
        doc = Nokogiri::XML(node.outer_xml)
        ns = { "t" => TEI }
        bibls = doc.xpath("//t:sourceDesc/t:bibl", ns)
        main, collation = bibls.partition { |bibl| bibl["type"] != "collation" }
        texts = doc.xpath("//t:editorialDecl/t:p", ns).map { |p| squeeze(p.text) }
        @header = Header.new(
          urn: nil, language: nil,
          title: squeeze(doc.at_xpath("//t:titleStmt/t:title", ns)&.text.to_s),
          edition: main.map { |bibl| squeeze(bibl.text) }.first,
          collation: collation.map { |bibl| squeeze(bibl.text) },
          licence: squeeze(doc.at_xpath("//t:availability/t:licence", ns)&.text.to_s),
          editorial: texts.find { |p| p.start_with?("Text:") }
        )
        skip!(node)
      end
    end
  end
end
