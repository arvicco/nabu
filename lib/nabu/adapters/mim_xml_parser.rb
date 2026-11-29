# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The Árni Magnússon Institute's tagged-corpus XML (parser family
    # "mim-xml"): a <mimDoc id> holding a TEI-like <teiHeader> and a
    # <text><body> of <div1 type="part" n> → <div2 type="chapter" n> →
    # <p n> → <s n> → <w lemma type>form</w> / <c type="punctuation">,
    # every word carrying its lemma and its Icelandic tagset analysis
    # string (the IFD/MÍM tags: nkeþ-s, sfg3eþ …). The format of the Saga
    # Corpus (Fornritin) release; the adapter (SagaCorpus) owns identity
    # and axes, this class owns the bytes.
    #
    # Streamed with Nokogiri::XML::Reader — the release's largest files
    # (Sturlunga 15.9 MB, Heimskringla 14.0 MB, Íslendinga þættir 6.8 MB)
    # are over the house DOM ceiling — expanding only the header and one
    # <s> at a time into a small DOM of its own.
    #
    # Surface: the tokens space-joined in file order, closing punctuation
    # (, . : ; ? ! … ) ] ») hugging the word before, opening punctuation
    # (( [ «) the word after; nothing else is touched — the corpus's own
    # tokenization (IceNLP) is the text, held verbatim.
    class MimXmlParser
      Header = Data.define(:id, :fields)
      # One <s>: its citation parts (the 1-based <div1> ordinal and the
      # div1 n, the <div2> n, the <p> n, the <s> n), the rendered text and
      # the token records ({"form", "lemma", "msd"} / {"form", "punct"}).
      Sentence = Data.define(:part, :part_name, :chapter, :paragraph, :number, :text, :tokens)

      CLOSING = [",", ".", ":", ";", "?", "!", "...", "..", "....", ")", "]", "»"].freeze
      OPENING = ["(", "[", "«"].freeze

      class Error < Nabu::Error; end

      # The document header only (a cheap read: the stream stops at
      # <text>). Raises Error on malformed XML.
      def self.header(path)
        new(path).header
      end

      def initialize(path)
        @path = path
      end

      def header
        each_node do |node|
          return header_from(node) if node.name == "teiHeader"
          break if node.name == "text"
        end
        nil
      end

      # Yields every Sentence in file order; returns the Header.
      def each_sentence
        header = nil
        part = 0
        part_name = chapter = paragraph = nil
        each_node do |node|
          case node.name
          when "teiHeader" then header = header_from(node)
          when "div1"
            part += 1
            part_name = node.attribute("n")
          when "div2" then chapter = node.attribute("n")
          when "p" then paragraph = node.attribute("n")
          when "s"
            yield sentence(node, part: part, part_name: part_name, chapter: chapter, paragraph: paragraph)
          end
        end
        header
      end

      private

      def each_node
        File.open(@path, encoding: "UTF-8") do |io|
          Nokogiri::XML::Reader(io).each do |node|
            yield node if node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT
          end
        end
      rescue Nokogiri::XML::SyntaxError => e
        raise Error, "#{File.basename(@path)} is not well-formed XML: #{e.message}"
      end

      def sentence(node, part:, part_name:, chapter:, paragraph:)
        element = fragment(node)
        tokens = element.element_children.map { |child| token(child) }
        Sentence.new(part: part, part_name: part_name, chapter: chapter, paragraph: paragraph,
                     number: element["n"], text: join(tokens), tokens: tokens)
      end

      def token(child)
        form = Normalize.nfc(child.text.strip)
        case child.name
        when "w" then { "form" => form, "lemma" => Normalize.nfc(child["lemma"].to_s), "msd" => child["type"] }
        when "c" then { "form" => form, "punct" => true }
        else raise Error, "#{File.basename(@path)}: unexpected <#{child.name}> in a sentence"
        end
      end

      def join(tokens)
        out = +""
        glue = true
        tokens.each do |token|
          form = token["form"]
          closing = token["punct"] && CLOSING.include?(form)
          out << " " unless glue || closing || out.empty?
          out << form
          glue = token["punct"] && OPENING.include?(form)
        end
        out
      end

      def header_from(node)
        root = fragment(node)
        fields = {
          "title" => text(root.at_xpath("fileDesc/titleStmt/title")),
          "mim_id" => text(root.at_xpath("fileDesc/publicationStmt/idno[@type='mim']")),
          "availability" => text(root.at_xpath("fileDesc/publicationStmt/availability/para[@lang='en']")),
          "processed" => root.at_xpath("fileDesc/publicationStmt/date")&.[]("value"),
          "work_title" => text(root.at_xpath("fileDesc/sourceDesc/biblStruct/analytic/title")),
          "author" => text(root.at_xpath("fileDesc/sourceDesc/biblStruct/analytic/author")),
          "collection" => text(root.at_xpath("fileDesc/sourceDesc/biblStruct/monogr/title")),
          "editors" => root.xpath("fileDesc/sourceDesc/biblStruct/monogr/editor").map { |e| text(e) },
          "publisher" => text(root.at_xpath("fileDesc/sourceDesc/biblStruct/monogr/imprint/publisher")),
          "pub_place" => text(root.at_xpath("fileDesc/sourceDesc/biblStruct/monogr/imprint/pubPlace")),
          "edition_year" => root.at_xpath("fileDesc/sourceDesc/biblStruct/monogr/imprint/date")&.[]("value"),
          "declared_words" => root.at_xpath("encodingDesc/tagsDecl/tagUsage[@gi='w']")&.[]("occurs")
        }
        Header.new(id: fields["mim_id"], fields: fields.reject { |_, value| value.nil? || value == "" || value == [] })
      end

      # One streamed element as a small DOM of its own; a truncated or
      # malformed element (the reader yields its start, outer_xml comes
      # back empty or broken) is an Error, never a silent nil.
      def fragment(node)
        root = Nokogiri::XML(node.outer_xml) { |config| config.strict.nonet }.root
        raise Error, "#{File.basename(@path)}: <#{node.name}> is truncated" unless root

        root
      rescue Nokogiri::XML::SyntaxError => e
        raise Error, "#{File.basename(@path)}: <#{node.name}> is not well-formed XML: #{e.message}"
      end

      def text(node)
        return nil unless node

        value = Normalize.nfc(node.text.gsub(/\s+/, " ").strip)
        value.empty? ? nil : value
      end
    end
  end
end
