# frozen_string_literal: true

require "nokogiri"
require_relative "agdt_xml_parser"

module Nabu
  module Adapters
    # Streaming parser for one PapyGreek treebank file
    # (github.com/papygreek/papygreek-treebanks, documentary/<series>/<file>.xml)
    # — a member of the `agdt-xml` family. The annotation is the AGDT 2.0
    # scheme (9-place postag, dependency head and relation) published as
    # flat self-closing <word/> elements like the Perseus release, but every
    # word carries TWO annotated layers: the original spelling of the papyrus
    # (orig_form / lemma_orig / postag_orig / relation_orig / head_orig) and
    # the editors' regularized spelling (form_reg / lemma_reg / …). The two
    # may differ in form, lemma, morphology and even syntax — that
    # difference is the treebank's point (README: "the linguistic
    # annotation of the reg and orig tokens may differ from one another,
    # revealing linguistic variation").
    #
    # == The format (read from the v3.0 files, 2026-12-13)
    #
    #   <treebank text_id="27741" format="aldt" version="1.5" xml:lang="grc">
    #     <annotator name=… role="approved" date="2022-06-27" layer="reg"/> …
    #     <document_meta name="p.giss.apoll.1.xml" series_name="p.giss.apoll"
    #       tm_id="19423" hgv_id="19423" date_not_before="113" date_not_after="115"
    #       place_name="Egypt: U15"/>
    #     <hand_meta name="m1" id="1">
    #       <text_type hypercategory="PRIVATE" category="Letter" subcategory="…"/>
    #       <person pg_id="410" tm_id="264247" role="author" name="Eudaimonis" …/>
    #     </hand_meta> …
    #     <sentence id="1">
    #       <word id="1" orig_form="Εὐδα[ι]μ̣ονὶς" lemma_orig="Εὐδαιμονίς" postag_orig="n-s---fn-"
    #             relation_orig="SBJ" head_orig="8" form_reg="…" lemma_reg="…" … line_n="1" hand="m1"/>
    #       <word id="8" orig_form="[0]" … artificial="elliptic" insertion_id="0000e"/>
    #
    # Files are small (the largest about 120 KB); the Reader is used anyway,
    # the family's one entry point.
    #
    # == Which layer is the passage text
    #
    # The REGULARIZED layer, the house rule for papyri: the held DDbDP
    # editions read "reg over orig" (DdbdpParser: a print edition prints
    # the regularized spelling and puts the original in the apparatus), so
    # the passage text and the lemma index here read the same layer the
    # held papyri-ddbdp text does. Each token's reg values are lifted into
    # the family's keys (form, lemma, postag, relation, head) and every
    # upstream attribute rides verbatim beside them, so the original
    # layer stays whole on every token (orig_form, lemma_orig, …), and the
    # passage carries the original layer's own reading text as the
    # "text_orig" annotation.
    #
    # == The reading form (Leiden+ to reading text)
    #
    # The word forms are papyri.info's Leiden+ transcription, sigla and
    # all ("Εὐδα[ι]μ̣ονὶς", "(λαμπρ(οτάτου))", "Την_.3[_.?]"). The token's
    # "form" is the reading the house DDbDP policy gives the same edition
    # (DdbdpParser class note): supplied letters, editorial additions
    # <…>, interlinear additions \…/, surplus letters {…} and resolved
    # abbreviations (…) read straight through; the underdot of an unclear
    # letter (U+0323), line-break bars, superscript carets, numeral
    # overlines and the PapyGreek split-word marks ⧙⧘ are typography and
    # drop, as do the interlinear mark "↕:", a vacat (vac.?) and the
    # editors' query "?" (Greek asks with ";"); a lost or illegible stretch
    # (_.3, _.?, _.ca.8?, _.vestig.?, whole lost lines _.?lin, an
    # untranscribed Aramaic line _.aramaic.ell.1lin) reads as the single
    # marker "[…]", runs of them as one; a deletion 〚…〛 keeps its letters
    # in ⟦…⟧; a glyph *name* (*filler*, *✕*, *†*) contributes nothing, as
    # DDbDP's <g>. The upstream form stays verbatim as form_reg /
    # orig_form. Twelve tokens of the release are a bare "$" (an unexplained
    # siglum standing for a word) and stay "$" — declared coarseness.
    #
    # == Tokens and lemmas
    #
    # Lemmas are screened by the family rule (AgdtXmlParser.screen_lemma):
    # punctuation (postag "u…": "punc1", "comma1") is a placeholder, never a
    # lemma; an empty lemma mints none. Placeholder nodes — the annotators'
    # artificial="elliptic" "[0]", and the 68 "[0]" nodes the release
    # leaves without the attribute (an understood subject such as
    # Φιλικώς) — keep "[0]" as their form, stay in the tree with their
    # lemma, and are out of the text.
    class PapygreekParser
      # The file's header facts.
      Header = Data.define(:text_id, :version, :lang, :annotators, :document_meta, :hands)

      # The reg-layer attribute → the family key it fills.
      REG_KEYS = { "lemma_reg" => "lemma", "postag_reg" => "postag", "relation_reg" => "relation",
                   "head_reg" => "head" }.freeze
      NORMALIZED = %w[orig_form lemma_orig form_reg lemma_reg].freeze
      GAP = "\u0000"
      GAP_PATTERN = /_\.(?:[a-z]+\.)*(?:\?+|\d+(?:-\d+)?)\??(?:lin)?/
      VACAT = /vac\.(?:\?|\d+)/
      GLYPH_NAME = /\*[^*\s]*\*/
      # A slash between digits is a fraction ("((1/2))" reads 1/2); any
      # other closes an interlinear addition.
      TYPOGRAPHY = %r{\(¨\)|↕:|-\?|(?<!\d)/|/(?!\d)|[\[\](){}<>\\|^¯⧘⧙❛❜?̣]}
      PLACEHOLDER = /\A\[\d+\]\z/
      private_constant :REG_KEYS, :NORMALIZED, :GAP, :GAP_PATTERN, :VACAT, :GLYPH_NAME, :TYPOGRAPHY, :PLACEHOLDER

      # The reading form of one Leiden+ word form (class note).
      def self.reading(form)
        text = form.to_s.gsub(GLYPH_NAME, "").gsub(VACAT, "").gsub(GAP_PATTERN, GAP)
        text = text.gsub(TYPOGRAPHY, "").tr("〚〛", "⟦⟧")
        Normalize.nfc(text.gsub(/#{GAP}+/o, "[…]"))
      end

      # An artificial or placeholder node (class note): out of the text.
      def self.placeholder?(token)
        !token["artificial"].nil? || token["form_reg"].to_s.match?(PLACEHOLDER)
      end

      # The header of +path+: root attributes, annotators (name, role,
      # layer, date — never the e-mail address), document_meta and the
      # hands with their text types and persons.
      def self.header(path)
        doc = SourceRead.binary_file(path) { |io| HeaderRead.new(Nokogiri::XML::Reader(io, path)).call }
        raise ParseError, "#{path}: no <document_meta>" unless doc.document_meta

        doc
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # One upstream word → its token: the reg layer in the family keys,
      # the reading form as "form", every upstream attribute verbatim.
      def self.token(attributes)
        token = attributes.to_h { |key, value| [key, NORMALIZED.include?(key) ? Normalize.nfc(value) : value] }
        REG_KEYS.each { |upstream, key| token[key] = token[upstream] if token.key?(upstream) }
        token["form"] = placeholder?(token) ? token["form_reg"] : reading(token["form_reg"])
        AgdtXmlParser.screen_lemma(token.compact)
      end

      # The reading text of one sentence in one layer: the reg layer reads
      # the tokens' forms, the orig layer the reading of each orig_form.
      def self.surface(tokens, layer: :reg)
        words = tokens.reject { |token| placeholder?(token) }
        words = words.map { |token| token.merge("form" => reading(token["orig_form"])) } if layer == :orig
        AgdtXmlParser.surface(words)
      end

      # The caller owns urn, language, title, metadata and the licence.
      def parse(path, urn:, language:, title: nil, metadata: {})
        sentences = SourceRead.binary_file(path) { |io| read_sentences(Nokogiri::XML::Reader(io, path), path) }
        document = Document.new(urn: urn, language: language, title: title, canonical_path: path, metadata: metadata)
        sentences.each_with_index do |sentence, sequence|
          text = self.class.surface(sentence[:tokens])
          next if text.empty?

          annotations = { "tokens" => sentence[:tokens] }
          orig = self.class.surface(sentence[:tokens], layer: :orig)
          annotations["text_orig"] = orig unless orig.empty? || orig == text
          document << Passage.new(urn: "#{urn}:#{sentence[:id]}", language: language, text: text,
                                  annotations: annotations, sequence: sequence)
        end
        raise ParseError, "#{path}: no <sentence> with a surface" if document.empty?

        document
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      private

      def read_sentences(reader, path)
        sentences = []
        reader.each do |node|
          next unless node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT

          case node.name
          when "sentence"
            id = node.attribute("id").to_s
            raise ParseError, "#{path}: <sentence> ##{sentences.size + 1} has no @id" if id.empty?

            sentences << { id: id, tokens: [] }
          when "word"
            sentences.last[:tokens] << self.class.token(node.attributes) if sentences.last
          end
        end
        sentences
      end

      # The header pass: everything before the first <sentence>.
      class HeaderRead
        READER = Nokogiri::XML::Reader
        ANNOTATOR_KEYS = %w[name role layer date].freeze
        PERSON_KEYS = %w[pg_id tm_id role name gender occupation honorific_epithet ethnic_label domicile age
                         education handwriting uncertain].freeze
        private_constant :READER, :ANNOTATOR_KEYS, :PERSON_KEYS

        def initialize(reader)
          @reader = reader
          @root = nil
          @annotators = []
          @meta = nil
          @hands = []
        end

        def call
          @reader.each do |node|
            next unless node.node_type == READER::TYPE_ELEMENT
            break if node.name == "sentence"

            element(node.name, node.attributes)
          end
          root = @root || {}
          Header.new(text_id: root["text_id"], version: root["version"], lang: root["xml:lang"] || root["lang"],
                     annotators: @annotators, document_meta: @meta, hands: @hands)
        end

        private

        def element(name, attributes)
          case name
          when "treebank" then @root = attributes
          when "annotator" then @annotators << present(attributes.slice(*ANNOTATOR_KEYS))
          when "document_meta" then @meta = attributes
          when "hand_meta" then @hands << { "name" => attributes["name"], "id" => attributes["id"], "persons" => [] }
          when "text_type" then @hands.last&.store("text_type", present(attributes))
          when "person" then @hands.last&.fetch("persons")&.push(present(attributes.slice(*PERSON_KEYS)))
          end
        end

        def present(hash)
          hash.reject { |_key, value| value.to_s.empty? }
        end
      end
      private_constant :HeaderRead
    end
  end
end
