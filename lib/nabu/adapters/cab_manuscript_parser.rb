# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # Parser family cab-ms: one Corpus Avesticum Berolinense manuscript
    # transliteration (get_manuscripttranslit.xql) — an XHTML-ish fragment
    # with TEI-like elements, not a TEI document. Pure: XML string in,
    # block records out; Nabu::Adapters::CabManuscripts mints the document.
    #
    # == Shape (read 2026-12-21, yasna/0005 and vishtasp/5010)
    #
    # <div id="manuscript_box_translit"><div id="manuscript_viewer"> holds an
    # <h3> ("Manuscript 0005") and the ceremony as nested <div type="stanza">
    # wrappers with <b> headings ("Y0: ", "Y0.5: ") around the stanza divs
    # that carry an xml:id (CAB's stanza number: "Y0.5", "VytVrS0.1"; @type
    # "stanza" or "Stanza"). A stanza holds <ab> blocks (@n "a", "YAV",
    # "Nerang.a" …; most with an xml:id, some ids repeated): the Avestan
    # recitation and, as xml:lang="pal" (often rend="red"), the Pahlavi
    # ritual instructions (nērang) and translation; a few pes/paz blocks.
    # Inline: <lb/> (a line break: a space) and <lb break="no"/> (inside a
    # word: no space), <pb n="1r"/> (the folio), <app> with three readings
    # — rdg type="orig" (what the manuscript wrote), "mod" (the corrected
    # reading) and "lit" (the two as segs) —, <abbr>, <expan>, <unclear>,
    # <gap extent unit>, <supplied>, <foreign>, comments (the editors'
    # notes on readings; dropped).
    class CabManuscriptParser
      XML_NS = "http://www.w3.org/XML/1998/namespace"
      # Pazand keeps upstream's paz (the cab-corpus fold: ISO's paz is
      # another language, so config/lect_overrides.yml reads it as the
      # registry's pal/pazand for this source) — except a paz block written
      # wholly in Pahlavi transliteration, which is Pahlavi (census of the
      # 894 paz blocks, 2026-12-23: one whole-Pahlavi block, lʾspyk; eight
      # more Pazand nērangs carry a heterogram or two — OD, PWN ŠM-Y — and
      # stay paz).
      LANGUAGES = { "av" => "ave", "pal" => "pal", "paz" => "paz", "pes" => "fas" }.freeze
      # A Pahlavi-transliteration word: a capital heterogram (ḆYN, ŠM-Y) or
      # a word carrying ʾ or a final ' (lʾspyk, bgwptn'). Numerals, roman
      # numerals and Leiden dots are neutral.
      PAHLAVI_WORD = /\A(?:\p{Lu}[\p{Lu}\p{Mn}-]*|\S*[ʾ']\S*)\z/
      NEUTRAL_WORD = /\A(?:[\d-]+|[IVX]+|\[\.*\]|\p{P}+)\z/
      DEFAULT_LANGUAGE = "ave"
      TITLE = /Manuscript\s+(\S+)/
      # A word joiner (U+2060) marks a <lb break="no"/> while a block is
      # built; it and the layout whitespace around it are then dropped.
      JOIN = "⁠"

      # One <ab>: its stanza, attributes, the folio it starts on, its text
      # (the manuscript's own readings) and the corrections its <app>s carry.
      Block = Data.define(:stanza, :id, :n, :language, :upstream_language, :rend, :folio, :text, :corrections)

      def initialize
        @folio = nil
      end

      # [manuscript number from the <h3>, [Block, …] in document order].
      def parse(xml, label:)
        doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
        root = doc.root or raise Nabu::ParseError, "#{label}: empty answer"
        number = root.at_xpath(".//h3")&.text.to_s[TITLE, 1]
        @folio = nil
        blocks = []
        walk(root, nil, blocks)
        [number, blocks]
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{label}: malformed XML — #{e.message}"
      end

      private

      # Document order: a <pb> moves the folio; a stanza div names the
      # stanza for the blocks under it; an <ab> is read whole.
      def walk(node, stanza, blocks)
        node.element_children.each do |child|
          case child.name
          when "pb" then @folio = child["n"]
          when "ab" then blocks << block(child, stanza)
          when "div" then walk(child, attr_id(child) || stanza, blocks)
          else walk(child, stanza, blocks)
          end
        end
      end

      def block(node, stanza)
        folio = @folio
        corrections = []
        text = squeeze(render(node, corrections))
        upstream = node.attribute_with_ns("lang", XML_NS)&.value
        language = LANGUAGES.fetch(upstream, DEFAULT_LANGUAGE)
        language = "pal" if upstream == "paz" && pahlavi_transliteration?(text)
        Block.new(stanza: stanza, id: attr_id(node), n: node["n"],
                  language: language, upstream_language: upstream,
                  rend: node["rend"], folio: folio, text: text, corrections: corrections)
      end

      # Every word Pahlavi-shaped (PAHLAVI_WORD), at least one of them;
      # words split on spaces and the transliteration's word dots.
      def pahlavi_transliteration?(text)
        words = text.split(/[\s.]+/).reject { |word| word.empty? || word.match?(NEUTRAL_WORD) }
        !words.empty? && words.all? { |word| word.match?(PAHLAVI_WORD) }
      end

      # The manuscript's text as written: an <app> reads its "orig" reading
      # (the "mod" correction is collected), a <gap> renders as Leiden dots
      # ("[..]" for two lost characters, "[...]" for lost words), a <pb>
      # inside the block moves the folio.
      # A <lb break="no"/> joins the word it splits: the layout whitespace
      # around it goes.
      def render(node, corrections, out = +"")
        node.children.each do |child|
          if child.text? then out << child.text
          elsif child.element? then render_element(child, corrections, out)
          end
        end
        out.gsub(/\s*#{JOIN}\s*/o, "")
      end

      def render_element(child, corrections, out)
        case child.name
        when "lb" then out << (child["break"] == "no" ? JOIN : " ")
        when "pb" then @folio = child["n"]
        when "app" then out << reading(child, corrections)
        when "gap" then out << gap(child)
        else render(child, corrections, out)
        end
      end

      def reading(app, corrections)
        orig = app.at_xpath("./rdg[@type='orig']")
        mod = app.at_xpath("./rdg[@type='mod']")
        written = squeeze(orig ? render(orig, []) : "")
        corrected = squeeze(mod ? render(mod, []) : "")
        unless corrected.empty? || corrected == written
          corrections << "#{written.empty? ? '∅' : written} → #{corrected}"
        end
        written
      end

      def gap(node)
        extent = node["extent"].to_i
        node["unit"] == "char" && extent.positive? ? "[#{'.' * extent}]" : "[...]"
      end

      def squeeze(text) = Nabu::Normalize.nfc(text.to_s.gsub(/\s+/, " ").strip)

      def attr_id(node) = node.attribute_with_ns("id", XML_NS)&.value
    end
  end
end
