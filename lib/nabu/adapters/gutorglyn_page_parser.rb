# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # One poem page of Gwaith Guto'r Glyn (gutorglyn.net/gutorglyn/poem/
    # ?poem-selection=<id>) — the `gutorglyn-html` family. Read 2026-12-24
    # on poems 1, 3 and 46a:
    #
    #   <title>               "3 – Moliant i Fathau Goch o Faelor" (number, en dash, title)
    #   #edited-text          the edited poem: per line a span "<metre>-line-number"
    #                         (cywydd, EUU — the englyn unodl union …) followed by
    #                         the line span "<metre>-line…"; names inside a line are
    #                         <a class="name"> links to the site's name index
    #                         (?placeID=… / ?personID=…)
    #   #paraphrase-tab       the editors' Modern Welsh paraphrase, .line-number + .line
    #   #translation-tab      the English translation, same shape; its first row (no
    #                         number) is the English title
    #   #english-explanatory-notes-tab
    #                         paragraphs "<i>Date</i><br>…", "<i>Metre and</i>
    #                         cynghanedd<br>…", "<i>Previous editions</i><br>…", then
    #                         line notes and the bibliography
    #
    # The manuscript transcriptions, images and stemma tabs are filled by
    # later requests the page makes; they are not in the page and not read.
    #
    # == Passage minting
    #
    # One passage per numbered line of the edited text, urn
    # "<document-urn>:<line number>" ("#2" on a repeated number), text the
    # line as printed (whitespace collapsed, NFC). Annotations: the line's
    # "translation" and "paraphrase" (same number), and its "places" /
    # "persons" mentions as {value, ref} (ref = the name-index URL).
    #
    # == Document metadata
    #
    # poem (the number as printed), title_en, metre (the note's body),
    # metre_form (the line spans' metre prefix), previous_editions, and the
    # editors' Date note: its fifteenth-century years (1400–1510; a range
    # written "1440–50" expands) give the composition envelope, the note
    # verbatim its raw; a note naming no such year dates nothing.
    class GutorglynPageParser
      NAME_INDEX = "https://www.gutorglyn.net"
      YEAR = /\b(1[45]\d\d)(?:\s*[–-]\s*(\d{2,4})\b)?/
      YEAR_RANGE = (1400..1510)

      # [not_before, not_after] from the fifteenth-century years +note+
      # names, or nil.
      def self.year_envelope(note)
        years = note.to_s.scan(YEAR).flat_map do |first, second|
          start = Integer(first, 10)
          [start, second && expand(start, second)].compact
        end
        years = years.select { |year| YEAR_RANGE.cover?(year) }
        years.empty? ? nil : years.minmax
      end

      def self.expand(start, tail)
        return Integer(tail, 10) if tail.size == 4

        Integer(start.to_s[0, 4 - tail.size] + tail, 10)
      end

      def parse(html, urn:, language:, canonical_path:)
        doc = Nokogiri::HTML(html)
        lines = edited_lines(doc)
        raise Nabu::ParseError, "#{canonical_path}: no edited lines" if lines.empty?

        document = Nabu::Document.new(urn: urn, language: language, title: clean(doc.at_css("title")&.text),
                                      canonical_path: canonical_path, metadata: metadata(doc, lines))
        add_passages(document, lines, translation: numbered(doc, "#translation-tab"),
                                      paraphrase: numbered(doc, "#paraphrase-tab"), language: language)
        document
      end

      Line = Data.define(:number, :text, :form, :names)
      private_constant :Line

      private

      def edited_lines(doc)
        doc.css("#edited-text span").filter_map do |number|
          klass = number["class"].to_s
          next unless klass.end_with?("-line-number")

          line = number.next_element
          next if line.nil? || !line["class"].to_s.include?("-line")

          text = clean(line.text)
          next if text.empty?

          Line.new(number: clean(number.text), text: text, form: klass.delete_suffix("-line-number"),
                   names: line.css("a.name"))
        end
      end

      def numbered(doc, tab)
        doc.css("#{tab} .line-number").each_with_object({}) do |number, map|
          key = clean(number.text)
          line = number.next_element
          next if key.empty? || line.nil? || map.key?(key)

          map[key] = clean(line.text)
        end
      end

      def add_passages(document, lines, translation:, paraphrase:, language:)
        seen = Hash.new(0)
        lines.each_with_index do |line, sequence|
          occurrence = (seen[line.number] += 1)
          tail = occurrence > 1 ? "#{line.number}##{occurrence}" : line.number
          document << Nabu::Passage.new(urn: "#{document.urn}:#{tail}", language: language,
                                        text: Nabu::Normalize.nfc(line.text), sequence: sequence,
                                        annotations: annotations(line, translation, paraphrase, occurrence))
        end
      end

      def annotations(line, translation, paraphrase, occurrence)
        first = occurrence == 1
        {
          "translation" => first ? present(translation[line.number]) : nil,
          "paraphrase" => first ? present(paraphrase[line.number]) : nil,
          "places" => mentions(line.names, "placeID"),
          "persons" => mentions(line.names, "personID")
        }.compact
      end

      def mentions(names, kind)
        found = names.select { |a| a["href"].to_s.include?("?#{kind}=") }.map do |a|
          { "value" => clean(a.text), "ref" => "#{NAME_INDEX}#{a['href']}" }
        end
        found.empty? ? nil : found
      end

      def metadata(doc, lines)
        notes = english_notes(doc)
        date_note = notes["Date"]
        envelope = self.class.year_envelope(date_note)
        title_en = doc.css("#translation-tab .line").first
        {
          "poem" => clean(doc.at_css("title")&.text)[/\A(\S+)\s+–/, 1],
          "title_en" => present(title_en && clean(title_en.text)),
          "metre" => notes["Metre and cynghanedd"],
          "metre_form" => lines.first.form,
          "previous_editions" => notes["Previous editions"] || notes["Previous edition"],
          "date_note" => envelope ? nil : date_note,
          "date" => envelope && { "not_before" => envelope.first, "not_after" => envelope.last,
                                  "class" => "composition", "raw" => date_note }
        }.compact
      end

      # The heading → body map of the English notes' leading paragraphs:
      # the heading is the paragraph's text before its first <br>.
      def english_notes(doc)
        doc.css("#english-explanatory-notes-tab p").each_with_object({}) do |para, notes|
          br = para.at_css("br")
          next unless br

          heading = clean(br.xpath("preceding-sibling::node()").map(&:text).join)
          body = clean(br.xpath("following-sibling::node()").map(&:text).join(" ").gsub(/\s+([.,:;])/, '\1'))
          notes[heading] ||= present(body)
        end
      end

      def present(text) = text.nil? || text.empty? ? nil : text

      def clean(text) = text.to_s.gsub(/[[:space:]]+/, " ").strip
    end
  end
end
