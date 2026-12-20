# frozen_string_literal: true

require "nokogiri"

require_relative "celtic_leiden"

module Nabu
  module Adapters
    # The Sheneset tractate TEI (Adapters::Sheneset): one file per Nag
    # Hammadi tractate under source/nhc_fulltext_split/tei/, every file one
    # <text type="witness" n="NHC <codex>,<tractate>"> whose body is a run of
    # <ab type="title|text|subscript|colophon|fragment"> blocks of <s>
    # segments (one row of the deposit's underlying segmented text each)
    # holding <w> tokens. Files are small (largest 3.5 MB, under the ~5 MB
    # Reader rule), so the walk is DOM.
    #
    # == Text policy (the Leiden vocabulary of CelticLeiden)
    #
    # - A segment's text is its <w> tokens joined by single spaces — the
    #   token division of the deposit's source file ("apparently the
    #   output of a morphological segmenter", the header says), never
    #   re-segmented here. In the 39 files with the automatic draft
    #   annotation the tokens sit inside <phr> bound groups; the groups are
    #   an unchecked automatic proposal, so they shape nothing — the walk
    #   reads straight through them and every file reads the same way.
    # - <gap> is the house GAP_MARKER "[…]" as its own token; its
    #   reason/unit/extent ride the "gaps" annotation (the EpiDoc family's
    #   shape). The deposit marks only line- and page-sized losses that its
    #   source file noted; there are no letter-level brackets, sublinear
    #   dots or supralinear strokes anywhere in it (README §4.2), so none
    #   can be carried.
    # - <supplied reason="lost-in-source-file" resp="#zp"> (the 39 annotated
    #   files) and <w resp="#zp"> (the other 17) mark the ⲍ and ⲯ letters
    #   the project restored where its source file had dropped them — a
    #   repair of the digital text, not an editor's restoration of a
    #   lacuna. The letters read through; the words carrying one are
    #   counted as "restored_words".
    # - The automatic draft lemma/POS/gloss attributes are not read (no
    #   lemma layer: they are unchecked by hand, and the house mints Coptic
    #   lemmas from checked annotation only — the coptic-scriptorium gate).
    class ShenesetTeiParser
      TEI_NS = "http://www.tei-c.org/ns/1.0"
      NS = { "t" => TEI_NS }.freeze

      ZP = "#zp"

      # "NHC II,2" / "NHC XI,2a" → codex, tractate.
      WITNESS = /\ANHC ([IVX]+),(\d+[a-z]?)\z/

      Segment = Data.define(:n, :text, :annotations)

      Result = Data.define(:codex, :tractate, :titles, :dialect, :date, :orig_place, :ms_name,
                           :repository, :pages, :annotated, :segments)

      def parse(xml, label:)
        doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
        text = doc.at_xpath("/t:TEI/t:text[@type='witness']", NS) or
          raise ParseError, "#{label}: no <text type=\"witness\">"
        match = WITNESS.match(text["n"].to_s) or
          raise ParseError, "#{label}: unreadable witness siglum #{text['n'].inspect}"
        header = doc.at_xpath("/t:TEI/t:teiHeader", NS) or raise ParseError, "#{label}: no teiHeader"
        Result.new(codex: match[1], tractate: match[2], titles: titles(header), dialect: dialect(header),
                   date: date(header), orig_place: header_text(header, ".//t:history/t:origin/t:origPlace"),
                   ms_name: header_text(header, ".//t:msIdentifier/t:msName"),
                   repository: repository(header), pages: header_text(header, ".//t:msItem/t:locus"),
                   annotated: annotated?(text), segments: segments(text))
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{label}: malformed XML (#{e.message})"
      end

      private

      def header_text(header, xpath)
        node = header.at_xpath(xpath, NS)
        node && squeeze(node.text)
      end

      def squeeze(text)
        value = Normalize.nfc(text.gsub(/[[:space:]]+/, " ").strip)
        value.empty? ? nil : value
      end

      # The untyped titles of the titleStmt, by language (the sub-title
      # describing the file is typed "sub" and skipped).
      def titles(header)
        header.xpath(".//t:fileDesc/t:titleStmt/t:title[not(@type)]", NS).each_with_object({}) do |title, map|
          lang = title["xml:lang"] or next
          value = squeeze(title.text) or next
          map[lang] ||= value
        end
      end

      def dialect(header)
        header_text(header, ".//t:msItem/t:textLang")
      end

      # The codices' origDate (notBefore/notAfter, "0300"/"0400") with its
      # prose as raw; nil when the header carries none.
      def date(header)
        node = header.at_xpath(".//t:history/t:origin/t:origDate", NS) or return nil
        from = year(node["notBefore"])
        to = year(node["notAfter"])
        return nil if from.nil? && to.nil?

        { "not_before" => from, "not_after" => to, "raw" => squeeze(node.text) }.compact
      end

      def year(value)
        value.to_s.match?(/\A-?\d+\z/) ? Integer(value, 10) : nil
      end

      def repository(header)
        parts = %w[settlement repository idno].filter_map { |name| header_text(header, ".//t:msIdentifier/t:#{name}") }
        parts.empty? ? nil : parts.join(", ")
      end

      def annotated?(text)
        !text.at_xpath(".//t:phr", NS).nil?
      end

      def segments(text)
        text.xpath(".//t:body//t:ab", NS).flat_map do |ab|
          part = ab["type"]
          ab.xpath("./t:s", NS).filter_map { |s| segment(s, part) }
        end
      end

      def segment(s_node, part)
        state = { tokens: [], gaps: [], restored: 0 }
        walk(s_node, state)
        return nil if state[:tokens].empty? || CelticLeiden.gap_only?(state[:tokens].join(" "))

        annotations = { "part" => part, "segment" => s_node["xml:id"] }.compact
        annotations["gaps"] = state[:gaps] unless state[:gaps].empty?
        annotations["restored_words"] = state[:restored] if state[:restored].positive?
        Segment.new(n: s_node["n"], text: Normalize.nfc(state[:tokens].join(" ")), annotations: annotations)
      end

      def walk(node, state)
        node.element_children.each do |child|
          case child.name
          when "w" then word(child, state)
          when "gap"
            state[:tokens] << CelticLeiden::GAP_MARKER
            state[:gaps] << CelticLeiden.gap_annotation(child)
          else walk(child, state)
          end
        end
      end

      def word(node, state)
        form = node.text.gsub(/[[:space:]]+/, "")
        return if form.empty?

        state[:tokens] << form
        restored = node["resp"] == ZP || !node.at_xpath(".//t:supplied[@resp='#{ZP}']", NS).nil?
        state[:restored] += 1 if restored
      end
    end
  end
end
