# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # Parser for Språkbanken's Sparv corpus XML (P77-6) — the sparv
    # family, first registrant Fornsvenska textbanken: <corpus> →
    # <text title date datefrom dateto> → <paragraph> → <sentence id> →
    # <w> tokens. The files ship bzip2-compressed and a part decompresses
    # to tens of MB, so this is SAX over the decompressed stream (the
    # house >5 MB rule), one pass per part yielding every text.
    #
    # Sentence text = the <w> element texts joined by single spaces —
    # upstream is tokenized (punctuation stands alone); the rejoin is the
    # honest rendering of a token stream with no layout layer. The <w>
    # ATTRIBUTES (posset/lemma/lex/variants — automatic fsvm
    # morphology-lexicon candidate sets, often multi-valued) are
    # deliberately NOT carried in v1: a candidate set is not attestation.
    #
    # Citation = <paragraph ordinal>.<sentence ordinal within the
    # paragraph> (upstream's sentence @id is an opaque hex pair — carried
    # verbatim as the "sentence_id" annotation, never minted from). A run
    # of sentences outside any <paragraph> (Bellman's page-level lines)
    # opens its own paragraph ordinal, so citations stay unique and in
    # order; a file with no paragraph layer at all (the SDHK charters)
    # cites one paragraph per text and the adapter may cite by the
    # sentence's ordinal in its text instead.
    #
    # Every <text> attribute rides verbatim in Text#attrs (author,
    # place, lang, published …), every <paragraph> attribute in
    # Sentence#paragraph_attrs (the town book's marginal), and the last
    # <page n> opened before a sentence in Sentence#page.
    class SparvParser
      # One parsed text: the attrs verbatim plus its sentences in order.
      Text = Data.define(:title, :date, :datefrom, :dateto, :sentences, :attrs)
      Sentence = Data.define(:id, :citation, :text, :ordinal, :page, :paragraph_attrs)

      # +key+ is the <text> attribute a document is minted from — a text
      # without it is a defect (the fsv parts: title; the SDHK parts: id).
      def initialize(key: "title")
        @key = key
      end

      # Parse one decompressed Sparv XML stream (an IO or a String) into
      # [Text, ...] in file order.
      def parse(io)
        handler = Handler.new(key: @key)
        Nokogiri::XML::SAX::Parser.new(handler).parse(io)
        raise ParseError, handler.defect if handler.defect

        handler.texts
      end

      # The SAX assembly: flat, regular, no recursion.
      class Handler < Nokogiri::XML::SAX::Document
        attr_reader :texts, :defect

        def initialize(key: "title")
          super()
          @key = key
          @texts = []
          @text = nil
          @paragraph = 0
          @sentence_in_paragraph = 0
          @in_paragraph = false
          @implicit = false
          @paragraph_attrs = {}
          @page = nil
          @sentence = nil
          @token = nil
          @defect = nil
        end

        def start_element(name, attrs = [])
          return if @defect

          case name
          when "text" then start_text(attrs.to_h)
          when "paragraph" then open_paragraph(attrs.to_h, explicit: true)
          when "page" then @page = attrs.to_h["n"]
          when "sentence" then start_sentence(attrs.to_h)
          when "w" then @token = +""
          end
        end

        def characters(string)
          @token << string if @token
        end

        def end_element(name)
          return if @defect

          case name
          when "w"
            token = @token.strip
            @token = nil
            @sentence[:tokens] << token if @sentence && !token.empty?
          when "sentence" then finish_sentence
          when "paragraph"
            @in_paragraph = false
            @implicit = false
          when "text" then finish_text
          end
        end

        private

        def start_text(attrs)
          @text = { attrs: attrs, sentences: [] }
          @paragraph = 0
          @in_paragraph = false
          @implicit = false
          @page = nil
        end

        def open_paragraph(attrs, explicit:)
          @paragraph += 1
          @sentence_in_paragraph = 0
          @paragraph_attrs = attrs
          @in_paragraph = explicit
          @implicit = !explicit
        end

        def start_sentence(attrs)
          open_paragraph({}, explicit: false) unless @in_paragraph || @implicit
          @sentence_in_paragraph += 1
          @sentence = { id: attrs["id"], citation: "#{@paragraph}.#{@sentence_in_paragraph}",
                        page: @page, paragraph_attrs: @paragraph_attrs, tokens: [] }
        end

        def finish_sentence
          sentence = @sentence
          @sentence = nil
          return unless sentence && !sentence[:tokens].empty?

          @text[:sentences] << Sentence.new(id: sentence[:id], citation: sentence[:citation],
                                            text: sentence[:tokens].join(" "),
                                            ordinal: @text[:sentences].size + 1, page: sentence[:page],
                                            paragraph_attrs: sentence[:paragraph_attrs])
        end

        def finish_text
          text = @text
          @text = nil
          return unless text

          attrs = text[:attrs]
          if attrs[@key].to_s.strip.empty?
            @defect = "a <text> without a #{@key} cannot mint a document"
            return
          end
          @texts << Text.new(title: attrs["title"], date: attrs["date"],
                             datefrom: attrs["datefrom"], dateto: attrs["dateto"],
                             sentences: text[:sentences], attrs: attrs)
        end
      end
    end
  end
end
