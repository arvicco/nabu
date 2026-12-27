# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The TEI of the Berlin Academy's digital edition of the Left Ginza
    # (github.com/telota/ginza_digitale_edition, public/data/, written in the
    # TELOTA ediarum environment) — the `ginza-tei` family. Read 2026-12-27 on
    # release 1.0.0 (commit 5d18715d4f46, 2025-09-09):
    #
    #   ginza_smala_manuscripts.xml — the critical text
    #     <listWit> <witness xml:id="v_…"><idno type="siglum">A</idno>
    #     <body> <div type="book" n="1"> <p> <pb n="1"/> <lb/> … text …
    #       <app type="variants"> <lem>…</lem> <rdg wit="#v_… #v_…"
    #            cause="omission|transposition|addition|dittography">…</rdg>
    #       apps nest inside lemmas; <rs type="term" key=…>, <persName key=…>,
    #       <placeName key=…> point at the glossaries; <hi rendition="#sup">
    #       superscript letters; one <g> (the Mandaic sign ࡞) as its character.
    #   ginza_smala_translation_de.xml — the German translation
    #     <div type="book" n> <div type="chapter" n> <p> <pb n/> <lb/> … text
    #   ginza_smala_glossary_{terms,persons,places}_de.xml — the keyed entries
    #     (item/label[@type=reg], person/persName[@type=reg]/name,
    #     place/placeName[@type=reg]).
    #
    # The pb/lb marks are the page and line of Petermann's edition (Berlin
    # 1867), the numbering the edition's introduction cites its parts by
    # ("S. 1-38,4" …): pb carries the page, and the line is the count of lb
    # marks on it. Both files carry the same marks, so one page.line address
    # names a Mandaic line and its German line.
    #
    # == Lines
    #
    # A line is the text from one lb to the next lb or pb, read in document
    # order through every element except <rdg> — the lemma text, the readings
    # left out — whitespace collapsed. A line with no text (a doubled <lb/> on
    # p. 34) is no line: lines are counted only when they carry text, as the
    # edition's own site counts them, so p. 34 has 24 lines in both files.
    #
    # Each <app> is recorded on the line where it opens: its lemma (the lem's
    # text, nested readings left out) and each reading with its witnesses as
    # sigla, its cause as upstream writes it and its text (none for an
    # omission). Nested apps are recorded each in its own right. Each named
    # term, person or place in the lemma text is an "entities" record (the
    # Store::EntityIndex shape): its type, its text as the line writes it,
    # the glossary's regularized label as key and the glossary id as ref.
    class GinzaTeiParser
      TEI = "http://www.tei-c.org/ns/1.0"
      NAME_TYPES = { "rs" => "term", "persName" => "person", "placeName" => "place" }.freeze

      Line = Data.define(:page, :line, :text, :part, :chapter, :apparatus, :entities)

      # +glossary+ maps a glossary key to its regularized label.
      def initialize(glossary: {})
        @glossary = glossary
      end

      # The lines of +path+ (either file), in order.
      def lines(path)
        doc = read(path)
        body = doc.at_xpath("//t:text/t:body", "t" => TEI) or
          raise Nabu::ParseError, "ginza-tei: #{path}: no body"
        @witnesses = witnesses(doc)
        @state = { page: nil, count: 0, open: nil, divs: {}, out: [] }
        walk(body)
        flush
        @state[:out]
      end

      # The glossary labels of the three glossary files under +dir+ that
      # exist, key => label.
      def self.glossary(paths)
        paths.select { |path| File.file?(path) }.each_with_object({}) do |path, labels|
          doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "ginza-tei"), &:strict)
          doc.xpath("//t:item | //t:person | //t:place", "t" => TEI).each do |entry|
            key = entry["xml:id"] or next
            label = entry.at_xpath("(t:label[@type='reg'] | t:persName[@type='reg'] | t:placeName[@type='reg'])[1]",
                                   "t" => TEI)
            text = squeeze(label&.text.to_s)
            labels[key] = text unless text.empty?
          end
        rescue Nokogiri::XML::SyntaxError => e
          raise Nabu::ParseError, "ginza-tei: #{path}: #{e.message}"
        end
      end

      def self.squeeze(text)
        text.gsub(/\s+/, " ").strip
      end

      private

      def read(path)
        Nokogiri::XML(SourceRead.utf8_file(path, label: "ginza-tei"), &:strict)
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "ginza-tei: #{path}: #{e.message}"
      end

      def witnesses(doc)
        doc.xpath("//t:listWit/t:witness", "t" => TEI).each_with_object({}) do |witness, sigla|
          siglum = witness.at_xpath("t:idno[@type='siglum']", "t" => TEI)&.text.to_s.strip
          sigla[witness["xml:id"]] = siglum unless siglum.empty?
        end
      end

      def walk(node)
        node.children.each do |child|
          if child.text?
            buffer << child.text
          elsif child.element?
            element(child)
          end
        end
      end

      def element(node)
        case node.name
        when "rdg" then nil
        when "pb" then page_break(node)
        when "lb" then line_break
        when "div" then division(node)
        when "app" then apparatus(node)
        when *NAME_TYPES.keys then name(node)
        else walk(node)
        end
      end

      def page_break(node)
        flush
        @state[:page] = node["n"].to_s.strip
        @state[:count] = 0
        @state[:open] = nil
      end

      def line_break
        flush
        @state[:open] = open_line
      end

      def division(node)
        type = node["type"]
        saved = @state[:divs].dup
        opened = type == "book" ? { part: node["n"], chapter: nil } : { type.to_sym => node["n"] }
        @state[:divs] = @state[:divs].merge(opened)
        walk(node)
        @state[:divs] = saved
      end

      def apparatus(node)
        lem = node.at_xpath("t:lem", "t" => TEI)
        entry = { "lemma" => self.class.squeeze(lemma_text(lem)),
                  "readings" => node.xpath("t:rdg", "t" => TEI).map { |rdg| reading(rdg) } }
        # A lemma that opens with a line break (the closing mark on p. 91)
        # belongs to the line it opens.
        leading = lem&.children&.find { |child| child.element? || !child.text.strip.empty? }
        current[:apparatus] << entry unless leading&.name == "lb"
        walk(lem) if lem
        current[:apparatus] << entry if leading&.name == "lb"
      end

      def reading(rdg)
        sigla = rdg["wit"].to_s.split.map { |ref| @witnesses.fetch(ref.delete_prefix("#"), ref.delete_prefix("#")) }
        text = self.class.squeeze(rdg.text)
        { "witnesses" => sigla, "cause" => rdg["cause"], "text" => (text unless text.empty?) }.compact
      end

      def name(node)
        current[:entities] << { "type" => NAME_TYPES.fetch(node.name), "text" => self.class.squeeze(lemma_text(node)),
                                "key" => @glossary[node["key"]], "ref" => node["key"] }.compact
        walk(node)
      end

      # The text of +node+ with every reading left out.
      def lemma_text(node)
        return "" if node.nil?

        node.children.map do |child|
          if child.text? then child.text
          elsif child.element? && child.name != "rdg" then lemma_text(child)
          else ""
          end
        end.join
      end

      # The open line, or — before a page's first lb — a holder whose text
      # joins the previous line.
      def current
        @state[:open] ||= { text: +"", apparatus: [], entities: [], divs: @state[:divs].dup, continuation: true }
      end

      def buffer
        current[:text]
      end

      def flush
        open = @state[:open]
        @state[:open] = nil
        return if open.nil?

        text = Nabu::Normalize.nfc(self.class.squeeze(open[:text]))
        if open[:continuation] || text.empty?
          carry(open, text)
        else
          @state[:count] += 1
          @state[:out] << Line.new(page: @state[:page], line: @state[:count].to_s, text: text,
                                   part: open[:divs][:part], chapter: open[:divs][:chapter],
                                   apparatus: open[:apparatus], entities: open[:entities])
        end
      end

      # Text before a page's first lb joins the line before it; an empty
      # line's apparatus and entities (none in release 1.0.0) join the next
      # line, never lost.
      def carry(open, text)
        last = @state[:out].last
        if open[:continuation] && last && !text.empty?
          @state[:out][-1] = last.with(text: "#{last.text} #{text}", apparatus: last.apparatus + open[:apparatus],
                                       entities: last.entities + open[:entities])
        else
          @state[:pending] = open
        end
      end

      # A new line, seeded with whatever an empty line left behind.
      def open_line
        line = { text: +"", apparatus: [], entities: [], divs: @state[:divs].dup }
        pending = @state.delete(:pending)
        return line if pending.nil?

        line[:text] << pending[:text] << " "
        line[:apparatus].concat(pending[:apparatus])
        line[:entities].concat(pending[:entities])
        line
      end
    end
  end
end
