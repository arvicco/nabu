# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # One OCP file in TEI that carries a DIPLOMATIC TRANSCRIPTION of one
    # manuscript (DeathJos.xml: the Ge'ez Death of Joseph from EMML 1939,
    # fols. 162r–168r) — the Ocp adapter's second grain beside the
    # grammateus books (Ocp class note).
    #
    # The file holds `<div type="edition" subtype="diplomatic">` with one
    # `<ab n="162r.a">` per manuscript column (folio + column; "168r.a-lower"
    # for the smaller-script block of the last folio), and beside it a
    # normalized edition and an English translation aligned by the same
    # column ids — both covering only the first columns in the draft.
    #
    # Passage = one diplomatic column, urn …:<column id>, its text the
    # transcription verbatim: the lines joined WITHOUT a separator (the
    # transcription breaks words across lines, and the script divides its
    # words with ፡ itself — the markup's line-break whitespace is
    # formatting), an abbreviation as written (<abbr>, never <expan>), an
    # original spelling as written (<orig>, never <reg>), a <gap> as "[…]".
    # The translation column with the same id rides as "translation". The
    # normalized edition is not taken (declared coarse: it has no
    # registered annotation layer).
    class OcpTeiTranscription
      DIPLOMATIC = /<div\b[^>]*\bsubtype="diplomatic"/
      GAP = "[…]"
      SKIPPED = %w[expan reg note].freeze

      # The manuscript's date, as the header's own history paragraph states
      # it (raw verbatim) — the witness's date, class artifact. Conversion
      # as in Ocp::WORK_DATES: "late 14th" → 1351..1400, "early 15th" →
      # 1401..1435, an "or" → the envelope.
      DATES = {
        "DeathJos" => { not_before: 1351, not_after: 1435,
                        raw: "Date: late 14th or early 15th century (Isaac 1990)." }
      }.freeze

      # A TEI file carrying a diplomatic transcription (a cheap string peek).
      def self.transcription?(content) = content.match?(DIPLOMATIC)

      def initialize(content, work:, path:)
        @doc = Nokogiri::XML(content, &:strict)
        @doc.remove_namespaces!
        @work = work
        @path = path
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{path}: malformed XML: #{e.message}"
      end

      def diplomatic
        @doc.at_xpath("//text//div[@type='edition'][@subtype='diplomatic']") or
          raise Nabu::ParseError, "#{@path}: no diplomatic edition"
      end

      def language = Ocp.language_code(diplomatic["lang"]) || Ocp.language_code(witness_language)

      def build(urn)
        code = language or raise Nabu::ParseError, "#{@path}: the transcription names no language"
        translations = translation_columns
        document = Nabu::Document.new(urn: urn, language: code, canonical_path: @path, title: title,
                                      metadata: metadata(code, translations))
        diplomatic.xpath(".//ab[@n]").each do |column|
          text = squeeze(diplomatic_text(column).gsub(/\s*\n\s*/, ""))
          next if text.empty?

          id = column["n"]
          annotations = { "ref" => id, "translation" => translations[id] }.compact
          document << Nabu::Passage.new(urn: "#{urn}:#{id}", language: code, text: text, annotations: annotations,
                                        sequence: document.passages.size)
        end
        raise Nabu::DocumentSkipped.new("#{@path}: no transcribed column", reason: "empty transcription") if
          document.passages.empty?

        document
      end

      private

      def title = squeeze(@doc.at_xpath("//titleStmt/title")&.text.to_s)

      def witness_language = @doc.at_xpath("//sourceDesc/msDesc")&.[]("lang")

      def translation_columns
        div = @doc.at_xpath("//text//div[@type='translation']") or return {}
        div.xpath(".//ab[@n]").to_h { |ab| [ab["n"], squeeze(diplomatic_text(ab))] }.reject { |_, v| v.empty? }
      end

      def diplomatic_text(node)
        node.children.each_with_object(+"") do |child, buffer|
          if child.text?
            buffer << child.text
          elsif child.element?
            next if SKIPPED.include?(child.name)

            buffer << (child.name == "gap" ? GAP : diplomatic_text(child))
          end
        end
      end

      def metadata(code, translations)
        ms = @doc.at_xpath("//sourceDesc/msDesc")
        siglum = ms && squeeze(ms.at_xpath("./msIdentifier/idno")&.text.to_s)
        {
          "work" => @work,
          "book_title" => title,
          "version_title" => "Diplomatic transcription",
          "editor" => squeeze(@doc.at_xpath("//titleStmt/respStmt/name")&.text.to_s),
          "edition_status" => squeeze(@doc.at_xpath("//publicationStmt/p")&.text.to_s),
          "witnesses" => siglum.to_s.empty? ? nil : [{ "abbrev" => siglum, "language" => code }],
          "translations" => translations.empty? ? nil : %w[translation],
          "date" => date
        }.reject { |_, value| value.nil? || value == "" }
      end

      def date
        entry = DATES[@work] or return nil

        { "not_before" => entry.fetch(:not_before), "not_after" => entry.fetch(:not_after),
          "raw" => entry.fetch(:raw), "basis" => "header", "class" => "artifact" }
      end

      def squeeze(text) = Nabu::Normalize.nfc(text.to_s.gsub(/\s+/, " ").strip)
    end
  end
end
