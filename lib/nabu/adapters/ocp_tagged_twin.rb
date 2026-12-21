# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # One OCP file in TEI that carries a LEMMATIZED, MORPHOLOGY-TAGGED twin
    # of a grammateus edition the Ocp adapter already parses (Ocp class
    # note): ApDan_TEI.xml, the Apocalypse of Daniel as Heiser and Penner's
    # Old Testament Greek Pseudepigrapha with Morphology (Lexham Press,
    # 2022) tags it, encoded by Ken M. Penner — one `<ab type="verse"
    # n="2.1">` per verse, one `<w lemma pos msd>` per word, `<pc>` for
    # punctuation. Its text is ApDan.xml's (the same Heiser–Penner Greek;
    # every one of the 170 verses word for word, checked 2026-12-21), so
    # the twin is never a document: its words ride the edition's passages
    # as the "tokens" layer — {form, lemma, pos, msd}, the TEI
    # att.linguistic values verbatim (punctuation carries no lemma and is
    # not a token) — and the lemma index reads them on the source's gold
    # tier.
    #
    # A verse joins its passage by the twin's @n = the passage's ref
    # segment, and only when the twin's words ARE the passage's words
    # (letters and marks compared word by word, NFC): a verse that
    # disagrees keeps no tokens and is counted ("mismatched"), never forced
    # onto a text it does not tag.
    #
    # The twin's own header licenses it CC BY-NC 4.0, stricter than the
    # repository's CC BY: the document that carries its tokens takes the
    # non-commercial class (license_override "nc") — the licence of what
    # the document holds, read from the header's <licence>.
    class OcpTaggedTwin
      # The twin file → the edition it tags (its work file stem) and the
      # language of the version its tokens ride.
      TWINS = { "ApDan_TEI.xml" => { work: "ApDan", language: "grc" } }.freeze
      NONCOMMERCIAL = %r{/by-nc|NonCommercial}
      NONCOMMERCIAL_CLASS = "nc"
      WORD = /[\p{L}\p{M}]+/

      Verse = Data.define(:ref, :tokens)

      # The twin for +work+ in +language+ beside the edition at +dir+, or nil.
      def self.for(dir, work:, language:)
        name, = TWINS.find { |_, spec| spec[:work] == work && spec[:language] == language }
        path = name && File.join(dir, name)
        path && File.file?(path) ? new(SourceRead.utf8_file(path, label: "ocp twin"), path: path) : nil
      end

      def self.twin?(name) = TWINS.key?(name)

      def self.edition_of(name) = TWINS.dig(name, :work)

      attr_reader :path

      def initialize(content, path:)
        @path = path
        @doc = Nokogiri::XML(content, &:strict)
        @doc.remove_namespaces!
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # ref ("2.1") → the verse's tokens.
      def verses
        @verses ||= @doc.xpath("//text//ab[@type='verse'][@n]").to_h do |verse|
          tokens = verse.xpath("./w").map do |word|
            { "form" => Normalize.nfc(word.text.strip), "lemma" => attr(word, "lemma"),
              "pos" => attr(word, "pos"), "msd" => attr(word, "msd") }.compact
          end
          [verse["n"].strip, tokens]
        end
      end

      # The passage text's tokens when the twin's words are that text's
      # words, else nil.
      def tokens_for(ref, text)
        tokens = verses[ref]
        return nil if tokens.nil? || tokens.empty?

        words = tokens.flat_map { |token| token["form"].scan(WORD) }
        words == Normalize.nfc(text).scan(WORD) ? tokens : nil
      end

      def licence = header_text("//publicationStmt/availability/licence")

      def licence_target = @doc.at_xpath("//publicationStmt/availability/licence")&.[]("target").to_s

      def license_class
        "#{licence} #{licence_target}".match?(NONCOMMERCIAL) ? NONCOMMERCIAL_CLASS : nil
      end

      def annotator = header_text("//titleStmt/respStmt/name")

      # The printed source the tags come from, as the header's <bibl>
      # states it: "Authors, Title (Publisher, Place, Year)".
      def source
        bibl = @doc.at_xpath("//sourceDesc/bibl") or return nil
        authors = bibl.xpath("./author").map { |node| node.text.strip }.join(" and ")
        imprint = %w[publisher pubPlace date].filter_map { |tag| bibl.at_xpath("./#{tag}")&.text&.strip }
        Normalize.nfc("#{authors}, #{bibl.at_xpath('./title')&.text&.strip} (#{imprint.join(', ')})")
      end

      private

      def attr(node, name)
        value = node[name].to_s.strip
        value.empty? ? nil : Normalize.nfc(value)
      end

      def header_text(xpath)
        text = @doc.at_xpath(xpath)&.text.to_s.gsub(/\s+/, " ").strip
        text.empty? ? nil : Normalize.nfc(text)
      end
    end
  end
end
