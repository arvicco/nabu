# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # The GiellaLT corpus XML family ("giellalt-xml"): the converted text
    # format the Giellatekno / Divvun corpus tooling (CorpusTools) writes for
    # every GiellaLT corpus repository — one <document xml:lang="…"> per
    # converted source file, a <header> of bibliographic metadata and a
    # <body> of <p> paragraphs (some inside <section> or <list>), with <em>
    # and <span type="quote"> inline. The format is the same across the
    # Saami, Finnic, Permic and other repositories, so this class carries no
    # language knowledge: the caller names the document urn and the repo.
    #
    # == Passages
    #
    # One passage per non-empty <p>, in document order, urn
    # "<doc urn>:<n>" where n is the paragraph's ordinal among ALL <p>
    # elements (empty paragraphs keep their number and mint nothing, so a
    # later upstream edit that fills one never renumbers its neighbours).
    # The text is the paragraph's text content with inline markup dropped,
    # whitespace runs collapsed to one space and a stray byte-order mark
    # (U+FEFF, an encoding artifact of the converted .txt sources) removed —
    # nothing else is touched. Annotations: "type" (upstream's paragraph
    # type: title, listitem …) when present.
    #
    # == Paragraph language — the guesser is not believed blindly
    #
    # CorpusTools runs a language guesser over every paragraph and writes
    # its verdict as <p xml:lang> (and <span xml:lang>). Read across the
    # fixture census the verdicts are often noise: a Kildin Sámi page
    # tagged Mansi, Udmurt and Hill Mari paragraph by paragraph; OCR'd Lule
    # Sámi of 1906 tagged Romanian, Estonian and Greenlandic. The header's
    # <multilingual> block, by contrast, is what the converter was TOLD the
    # file contains (borg1861: Finnish and Swedish beside Inari Sámi; the
    # 1757 Leem sermon: Danish). So a paragraph takes its own xml:lang as
    # its passage language only when the header declares that language;
    # every other verdict rides the passage annotation "lang_guess" and the
    # passage keeps the document language.
    class GiellaltXmlParser
      Parsed = Data.define(:language, :title, :metadata, :passages)

      # The header's person fields → the name string ("Ignasz Halász").
      PERSON_FIELDS = %w[author translator].freeze
      BOM = "﻿"

      # +path+ — a converted XML file; +urn+ — the document urn;
      # +fallback_language+ — the repository's language when the root
      # carries no xml:lang. Raises Nabu::ParseError on malformed XML.
      def parse(path, urn:, fallback_language:)
        xml = Nokogiri::XML(SourceRead.utf8_file(path, label: "giellalt-xml"), &:strict)
        root = xml.root
        raise Nabu::ParseError, "#{path}: root is <#{root&.name}>, not <document>" unless root&.name == "document"

        language = present(root["xml:lang"]) || fallback_language
        header = root.at_xpath("header")
        meta = header ? header_metadata(header) : {}
        declared = meta.fetch("declared_languages", [])
        Parsed.new(language: language, title: meta["title"], metadata: meta,
                   passages: passages(root, urn: urn, language: language, declared: declared))
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{path}: malformed XML (#{e.message})"
      end

      private

      def passages(root, urn:, language:, declared:)
        root.xpath("body//p").each_with_index.filter_map do |p, index|
          text = clean(p.text)
          next if text.empty?

          annotations = {}
          annotations["type"] = p["type"] if present(p["type"])
          guess = present(p["xml:lang"])
          guess = nil if guess == language
          own = guess if guess && declared.include?(guess)
          annotations["lang_guess"] = guess if guess && !own
          { urn: "#{urn}:#{index + 1}", language: own || language, text: text, annotations: annotations }
        end
      end

      def clean(text)
        Nabu::Normalize.nfc(text.delete(BOM).gsub(/[[:space:]]+/, " ").strip)
      end

      def header_metadata(header)
        meta = {}
        put(meta, "title", text_at(header, "title"))
        put(meta, "genre", present(header.at_xpath("genre")&.[]("code")))
        PERSON_FIELDS.each { |field| put(meta, "#{field}s", persons(header, field)) }
        put(meta, "translated_from", present(header.at_xpath("translated_from")&.[]("xml:lang")))
        put(meta, "year", year(text_at(header, "year")))
        put(meta, "year_raw", text_at(header, "year")) unless meta["year"]
        put(meta, "place", text_at(header, "place"))
        put(meta, "publisher", text_at(header, "publChannel/publication/publisher"))
        put(meta, "collection", text_at(header, "collection"))
        put(meta, "orthography", text_at(header, "orthography"))
        put(meta, "conversion", present(header.at_xpath("conversion_status")&.[]("type")))
        put(meta, "availability", availability(header))
        put(meta, "original_url", original_url(text_at(header, "origFileName")))
        put(meta, "declared_languages", header.xpath("multilingual/language").filter_map { |l| present(l["xml:lang"]) })
        put(meta, "parallel_texts", header.xpath("parallel_text").filter_map { |l| present(l["xml:lang"]) }.uniq)
        meta
      end

      # Upstream's availability verdict: <free/> or <license type="…"/>.
      def availability(header)
        node = header.at_xpath("availability/*")
        return nil unless node
        return "free" if node.name == "free"

        [node.name, present(node["type"])].compact.join(":")
      end

      # Only a web address is provenance; the converters also write local
      # working paths (/Users/…, ../Laakkaamus_Samita/…) that say nothing
      # about the text.
      def original_url(value)
        value if value&.match?(%r{\Ahttps?://})
      end

      def persons(header, field)
        header.xpath("#{field}/person").filter_map do |person|
          present([person["firstname"], person["lastname"]].map { |part| present(part) }.compact.join(" "))
        end
      end

      # A four-digit year in the header's own field; anything else (a
      # range, prose) rides raw.
      def year(value)
        value.to_i if value&.match?(/\A\d{4}\z/)
      end

      def text_at(node, xpath)
        present(node.at_xpath(xpath)&.text&.then { |text| clean(text) })
      end

      def put(meta, key, value)
        return if value.nil? || (value.respond_to?(:empty?) && value.empty?)

        meta[key] = value
      end

      def present(value)
        value = value&.strip
        value.nil? || value.empty? ? nil : value
      end
    end
  end
end
