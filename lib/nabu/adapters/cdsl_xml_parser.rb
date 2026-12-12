# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"
require_relative "../slp1"

module Nabu
  module Adapters
    # The record primitives every Cologne Digital Sanskrit Lexicon (CDSL)
    # XML file shares — the base of the cdsl-xml parser family (MW's
    # MwXmlParser and the generic CdslDictionaryParser of the other
    # dictionaries).
    #
    # One overall schema across the Cologne dictionaries: inside the root
    # element (<mw>, <pwg>, <bhs> …) ONE RECORD PER LINE, each
    # <H1>…</H1> (MW also H2–H4 and lettered continuations) holding
    # <h><key1/><key2/>[<hom/>]</h> (key1 = the SLP1 headword, key2 = the
    # print spelling with accents and compound seams), <body> (the
    # per-dictionary markup) and <tail><L/><pc/></tail> (Cologne's stable
    # record id and the scan page-column). Files run to 65 MB, so records
    # are parsed line by line (no DOM over the whole — CLAUDE.md's >5 MB
    # rule).
    #
    # What is shared here: the line → record parse, the display render
    # (<s> SLP1 → IAST, sense breaks as lines, technical elements
    # skipped), the @n restoration of elliptical citations, and the gloss
    # collection walk. What each dictionary adds (grouping, gloss rule,
    # citation resolution, the MW cognate/crossref layers) lives in the
    # subclass.
    class CdslXmlParser
      # Record element names a line may open with. MW alone uses H2–H4 and
      # the lettered continuations; the others ship H1 only.
      RECORD_TAG = /\AH[1-4][ABCE]?\z/

      # Body elements that never contribute display text: page/column
      # apparatus, machine-readable info, print marks.
      SKIPPED_ELEMENTS = %w[info pb pc pcol lbinfo note mark edit pic C H P vlex sic hwtype].freeze

      private

      # The family label error messages carry ("mw-xml", "cdsl-xml").
      def family = "cdsl-xml"

      # One line → { tag:, key1:, key2:, hom:, l:, pc:, body: } or nil for
      # the frame lines (<?xml…, DOCTYPE, comments, the root element).
      def parse_record(line)
        return nil unless line.lstrip.start_with?("<H")

        element = Nokogiri::XML.fragment(line).children.find(&:element?)
        return nil if element.nil? || !element.name.match?(RECORD_TAG)

        {
          tag: element.name,
          key1: element.at_xpath("h/key1")&.text.to_s,
          key2: element.at_xpath("h/key2")&.text.to_s,
          hom: element.at_xpath("h/hom")&.text.to_s,
          l: element.at_xpath("tail/L")&.text.to_s,
          pc: element.at_xpath("tail/pc")&.text.to_s,
          body: element.at_xpath("body")
        }
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{family}: unparseable record line: #{e.message}"
      end

      # -- display render ------------------------------------------------------

      def render(node)
        buffer = +""
        walk(node, buffer)
        buffer.gsub(/[ \t]+/, " ").gsub(/ *\n+ */, "\n").strip
      end

      def walk(node, buffer)
        node.children.each do |child|
          if child.text?
            buffer << child.text.gsub(/\s+/, " ")
          elsif child.element?
            walk_element(child, buffer)
          end
        end
      end

      def walk_element(child, buffer)
        case child.name
        when "s" then buffer << sanskrit(child)
        when "div", "br", "lb" then buffer << "\n"
        when *self.class::SKIPPED_ELEMENTS then nil
        else walk(child, buffer)
        end
      end

      # <s> SLP1 → IAST. <srs/> marks a sandhi long vowel printed with a
      # circumflex (mw-meta2) — rendered as the combining circumflex on the
      # preceding vowel; <shortlong/> (may-be-long) adds nothing.
      def sanskrit(node)
        out = +""
        node.children.each do |child|
          if child.text?
            out << Nabu::Slp1.to_iast(child.text)
          elsif child.element? && child.name == "srs"
            out << "̂"
          end
        end
        out.unicode_normalize(:nfc)
      end

      # -- gloss collection ----------------------------------------------------

      # Walk the body's direct children; the block classifies each as
      # :take / :skip / :stop. Taken elements render like the display body.
      def collect_gloss(body)
        buffer = +""
        body.children.each do |child|
          case yield(child)
          when :stop then break
          when :take
            child.text? ? buffer << child.text.gsub(/\s+/, " ") : walk_element(child, buffer)
          end
        end
        text = buffer.tr("\n", " ").strip
        text.empty? ? nil : text
      end

      # Balanced-paren strip of ONE leading "(…)," group — the dictionaries
      # open many entries with a parenthetical etymology before the gloss.
      def strip_leading_parenthetical(text)
        return text unless text.start_with?("(")

        depth = 0
        text.each_char.with_index do |char, index|
          depth += 1 if char == "("
          depth -= 1 if char == ")"
          return text[(index + 1)..].sub(/\A[\s,]+/, "") if depth.zero?
        end
        text
      end

      # -- citations -----------------------------------------------------------

      # The @n attribute restores the elided context of continuation
      # citations upstream pre-resolved: print "15" carries
      # n="RV. viii, 96," → "RV. viii, 96, 15".
      def restored_label(element)
        restored = [element["n"], element.text].compact.join(" ")
        restored.gsub(/\s+/, " ").strip
      end
    end
  end
end
