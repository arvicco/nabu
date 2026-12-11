# frozen_string_literal: true

require "nokogiri"

require_relative "source_read"

module Nabu
  module Adapters
    # The `rkts-etext` parser family: the readers behind the rKTs Kanjur
    # witnesses (Resources for Kanjur and Tanjur Studies, Vienna;
    # github.com/brunogml/rKTs). Two upstream shapes, both small flat XML:
    #
    # - the per-edition CATALOGUE (Collections/<sigla> <name>/<sigla>.xml):
    #   <outline> of <item>s, one per text of that edition — <rkts> (the
    #   rKTs Kanjur kernel id, the work key shared by every edition),
    #   <ref> (the edition's own number with its sigla, "H21", "J8(b)"),
    #   one <loc> per physical volume the text occupies (<json> names the
    #   e-text volume file, <voln> the volume number, <psection> the canon
    #   section, <p> the folio-line span "248b7-252b2"), <tib>/<skttrans>
    #   the edition's own titles in EWTS, the colophon persons
    #   (<translator>/<revisor> with a BDRC person id in <rid>), and the
    #   bam po / chapter sub-spans (not read: sub-text structure, not
    #   identity).
    # - the per-volume E-TEXT (etexts/<sigla>/<json>.xml): <list> of
    #   <item><p>folio-line</p><section/><text>EWTS</text></item>, one
    #   per printed line, in reading order. The label is upstream's own
    #   folio-side-line ("252b2"; inserted folios read "133c1"/"1'a6").
    #
    # Labels are compared whitespace-compacted (a handful of e-text labels
    # carry a stray space, "35a 1"). Text is returned verbatim; the adapter
    # owns identity, spans and the NFC boundary.
    module RktsParser
      Translator = Data.define(:name, :rid)
      Loc = Data.define(:json, :voln, :section, :span)
      Item = Data.define(:ref, :rkts, :title, :sanskrit_title, :locs, :translators, :revisors)
      Line = Data.define(:label, :text)

      module_function

      # Every <item> of one edition catalogue, in catalogue order. A field
      # upstream leaves empty reads as nil (a ref-less item is returned —
      # the adapter skips it by rule and counts it).
      def read_catalog(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "rkts catalogue"))
        doc.xpath("/outline/item").map { |node| item(node) }
      end

      # The folio lines of one e-text volume, in file order. An empty file
      # (upstream ships one placeholder) reads as no lines.
      def read_volume(path)
        return [] if File.empty?(path)

        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "rkts e-text volume"))
        doc.xpath("/list/item").map do |node|
          Line.new(label: compact(node.at_xpath("p")&.text), text: node.at_xpath("text")&.text.to_s)
        end
      end

      # The catalogue span as [start candidates, end candidates]; an empty
      # list is an open end. A one-label span starts and ends on that line.
      # A doubled folio number ("281/285a1") tries itself, then each reading.
      def span_candidates(span)
        text = compact(span)
        from, to = text.include?("-") ? text.split("-", 2) : [text, text]
        [label_candidates(from), label_candidates(to)]
      end

      # Upstream's "252b2" as the house page.line citation "252b.2" (the
      # derge-kangyur shelf's grain, so witnesses cite alike); a shape
      # without a trailing line number stays verbatim.
      def passage_label(label)
        match = /\A(.*\D)(\d+)\z/.match(label)
        match ? "#{match[1]}.#{match[2]}" : label
      end

      # The folio number a label starts with (nil when it starts otherwise).
      def folio_number(label)
        match = /\A(\d+)/.match(label.to_s)
        match && Integer(match[1], 10)
      end

      def label_candidates(label)
        return [] if label.nil? || label.empty?

        doubled = %r{\A(\d+)/(\d+)(\D.*)\z}.match(label)
        doubled ? [label, "#{doubled[1]}#{doubled[3]}", "#{doubled[2]}#{doubled[3]}"] : [label]
      end

      def compact(text)
        text.to_s.gsub(/\s+/, "")
      end

      def item(node)
        Item.new(
          ref: field(node, "ref"), rkts: field(node, "rkts"),
          title: field(node, "tib"), sanskrit_title: field(node, "skttrans"),
          locs: node.xpath("./loc").map { |loc| loc(loc) },
          translators: persons(node, "translator"), revisors: persons(node, "revisor")
        )
      end

      def loc(node)
        voln = field(node, "voln")
        Loc.new(json: field(node, "json"), voln: voln && /\A\d+\z/.match?(voln) ? Integer(voln, 10) : nil,
                section: field(node, "psection"), span: field(node, "p").to_s)
      end

      def persons(node, tag)
        node.xpath("./#{tag}").filter_map do |person|
          name = person.children.select(&:text?).map(&:text).join.strip
          next if name.empty?

          rid = person.at_xpath("rid")&.text.to_s.strip
          Translator.new(name: name, rid: rid.empty? ? nil : rid)
        end
      end

      def field(node, tag)
        value = node.at_xpath("./#{tag}")&.text.to_s.strip
        value.empty? ? nil : value
      end
    end
  end
end
