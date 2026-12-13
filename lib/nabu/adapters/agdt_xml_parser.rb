# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # Streaming parser for one file of the Perseus Ancient Greek and Latin
    # Dependency Treebank release (github.com/PerseusDL/treebank_data,
    # v2.1/<Language>/texts/*.xml) — the `agdt-xml` parser family. A
    # standalone, individually tested component; the adapter owns identity,
    # the work table and the fetch.
    #
    # == Why a family of its own
    #
    # The house reads two cousins of this annotation, neither of which takes
    # these files as they are: GlauxParser reads GLAUx's re-export (its own
    # struct_id sentence key, div_book/div_chapter citation, a per-sentence
    # manual/auto tier), PmlTreebankParser reads TrEd's PML (the head is the
    # parent element, no head attribute). The release XML is the AGLDT's own
    # publication form: a sentence's @id and @subdoc, a word's attributes
    # flat on a self-closing <word/>. The conventions below follow those two
    # siblings — artificial and punctuation tokens out of the text and the
    # lemma lane (GLAUx), homograph indices split and placeholders screened
    # (PML) — so one tagset reads one way across the three. The Greek half
    # of the release has the same shape, so the family serves it unchanged.
    #
    # == The format (read from the v2.1 files, 2026-12-13)
    #
    #   <treebank version="2.1" xml:lang="la" format="aldt" cts="urn:cts:latinLit:phi0448.phi001.perseus-lat1.tb">
    #     <header> releaseDate, annotationScheme, fileDesc/editionStmt/respStmt*,
    #              fileDesc/biblStruct/monogr (author, title, editor, imprint, biblScope) </header>
    #     <body>
    #       <sentence id="1" subdoc="2.1" document_id="urn:cts:latinLit:phi0448.phi001.perseus-lat1">
    #         <word id="2" form="esset" lemma="sum1" postag="v3sisa---" relation="ADV"
    #               cite="urn:cts:latinLit:phi0448.phi001:2.1" head="1"/>
    #         <word id="6" insertion_id="004e" form="[0]" artificial="elliptic" relation="PRED" head="0"/>
    #       </sentence> …
    #
    # The Greek files run to 20 MB, so the only entry point is
    # Nokogiri::XML::Reader — never a DOM, the header included.
    #
    # == Passages (sentence = passage)
    #
    # urn "<document urn>:<sentence @id>" (unique per file — the id UD's
    # conversions carry in their sent_ids); sequence = document order;
    # annotations "tokens" (below) and "citation" = @subdoc when upstream
    # filled it (Tacitus and the Res Gestae leave it empty: no citation).
    # A sentence without @id is a ParseError; a sentence with no surface
    # (all artificial) mints no passage.
    #
    # == The surface
    #
    # Word forms in file order, space-separated, NFC. Artificial tokens
    # (artificial="elliptic": the annotators' reconstruction nodes, "[0]",
    # or an understood "est") add nothing. Closing punctuation glues left,
    # an opening bracket glues right. ENCLITICS: the treebank splits -que,
    # -ve/-ue, -ne and -n off their host; the text joins them back
    # ("litteris -que" → "litterisque"), since the written word is one.
    # A hyphenated token ("-que") always follows its host. A bare enclitic
    # ("que", "ve" — never a free word in Latin) follows its host in the
    # revised files but precedes it in the files the release left
    # unrevised (its README: "Enclitic particles (-que, -ve, -ne) restored
    # in their correct position" lists the revised ones), so the caller
    # says which order its file keeps (+enclitics_precede+). A bare "ne"
    # is the negative/conjunction as often as the enclitic and stays a
    # word (declared coarseness).
    #
    # == Tokens and lemmas
    #
    # Every upstream word attribute rides verbatim, in upstream order, and
    # the lemma is screened:
    # - punctuation (postag beginning "u", or a form that is all
    #   punctuation — the Vulgate's quotation marks carry an empty postag)
    #   and the placeholder "other" keep the value as "lemma_placeholder"
    #   and carry NO "lemma" (the lemma pool stays clean: no "comma1",
    #   "punc1", "QUOTE1");
    # - an empty lemma mints none (the attribute is dropped);
    # - a homograph index is split off ("sum1" → "sum" + lemma_homograph
    #   "1"; "bonum#1" likewise) and a leading enclitic hyphen dropped
    #   ("-que1" → "que"), so the lemma index keys on the dictionary form;
    #   whenever the lemma changed, "lemma_upstream" keeps upstream's value
    #   verbatim.
    # The 9-place postag rides unaltered: the morph façade decodes it at
    # query time (Query::MorphFacets AGDT_FIELDS).
    class AgdtXmlParser
      # The header facts: the root's attributes and the bibliographic
      # record (monogr children by element name, imprint flattened; empty
      # elements absent), respStmt lines as "name — resp".
      Header = Data.define(:cts, :lang, :version, :format, :release_date, :annotation_scheme, :bibl,
                           :responsibilities)

      PLACEHOLDER_LEMMAS = %w[other].freeze
      PUNCTUATION_FORM = /\A[\p{P}\p{S}]+\z/
      GLUE_LEFT = /\A[,.;:?!)\]]+\z/
      GLUE_RIGHT = /\A[(\[]\z/
      HOMOGRAPH = /\A(?<lemma>.*[^\d#])#?(?<index>\d+)\z/
      HYPHENATED_ENCLITIC = /\A-(?:que|ve|ue|ne|n|dum|ce)\z/i
      BARE_ENCLITIC = /\A(?:que|ve|ue)\z/i
      MONOGR_FIELDS = %w[author title editor biblScope].freeze
      IMPRINT_FIELDS = %w[publisher pubPlace date].freeze
      private_constant :PLACEHOLDER_LEMMAS, :PUNCTUATION_FORM, :GLUE_LEFT, :GLUE_RIGHT, :HOMOGRAPH,
                       :HYPHENATED_ENCLITIC, :BARE_ENCLITIC, :MONOGR_FIELDS, :IMPRINT_FIELDS

      # The header of +path+, read with the Reader up to <body>.
      def self.header(path)
        SourceRead.binary_file(path) { |io| HeaderRead.new(Nokogiri::XML::Reader(io, path)).call }
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # One token's lemma screened (class note); the other keys untouched.
      def self.screen_lemma(token)
        return token unless token.key?("lemma")

        lemma = token["lemma"]
        return token.except("lemma") if lemma.empty?
        return token.except("lemma").merge("lemma_placeholder" => lemma) if placeholder?(token)

        match = HOMOGRAPH.match(lemma)
        base = (match ? match[:lemma] : lemma).delete_prefix("-")
        return token if base == lemma || base.empty?

        out = token.merge("lemma" => base)
        out["lemma_homograph"] = match[:index] if match
        out.merge("lemma_upstream" => lemma)
      end

      def self.placeholder?(token)
        PLACEHOLDER_LEMMAS.include?(token["lemma"]) || punctuation?(token)
      end

      def self.punctuation?(token)
        token["postag"].to_s.start_with?("u") || token["form"].to_s.match?(PUNCTUATION_FORM)
      end

      # The reading text of one sentence's tokens (class note, "The
      # surface").
      def self.surface(tokens, enclitics_precede: false)
        words = []
        pending = nil
        glue_next = false
        tokens.each do |token|
          next if token["artificial"]

          form = token["form"].to_s
          next if form.empty?

          if form.match?(HYPHENATED_ENCLITIC) && !words.empty? then words[-1] += form.delete_prefix("-")
          elsif form.match?(BARE_ENCLITIC) && enclitics_precede then pending = form
          elsif (form.match?(BARE_ENCLITIC) || form.match?(GLUE_LEFT)) && !words.empty? then words[-1] += form
          else
            unless form.match?(PUNCTUATION_FORM)
              form += pending.to_s
              pending = nil
            end
            glue_next && !words.empty? ? words[-1] += form : words << form
            glue_next = form.match?(GLUE_RIGHT)
          end
        end
        words << pending if pending
        Normalize.nfc(words.join(" "))
      end

      # Same signature family as the house parsers: the caller owns urn,
      # language, title, metadata and the licence.
      def parse(source, urn:, language:, title: nil, metadata: {}, license_override: nil, canonical_path: nil,
                enclitics_precede: false)
        path = canonical_path || (source.is_a?(String) ? source : source.path)
        sentences = read_sentences(source, path)
        document = Document.new(urn: urn, language: language, title: title, canonical_path: path,
                                metadata: metadata, license_override: license_override)
        sentences.each_with_index do |sentence, sequence|
          text = self.class.surface(sentence[:tokens], enclitics_precede: enclitics_precede)
          next if text.empty?

          document << Passage.new(urn: "#{urn}:#{sentence[:id]}", language: language, text: text,
                                  annotations: annotations(sentence), sequence: sequence)
        end
        raise ParseError, "#{path}: no <sentence> with a surface" if document.empty?

        document
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      private

      def read_sentences(source, path)
        if source.is_a?(String)
          SourceRead.binary_file(source) { |io| Sentences.new(Nokogiri::XML::Reader(io, path), path).call }
        else
          Sentences.new(Nokogiri::XML::Reader(source, path), path).call
        end
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      def annotations(sentence)
        result = { "tokens" => sentence[:tokens].map { |token| self.class.screen_lemma(token) } }
        result["citation"] = sentence[:subdoc] unless sentence[:subdoc].to_s.empty?
        result
      end

      # The header pass: the root attributes, then text of the header
      # elements read, stopping at <body>.
      class HeaderRead
        READER = Nokogiri::XML::Reader
        BIBL_FIELDS = (MONOGR_FIELDS + IMPRINT_FIELDS).freeze
        HEADER_FIELDS = %w[releaseDate annotationScheme].freeze
        RESP_PARTS = %w[persName name resp].freeze
        private_constant :READER, :BIBL_FIELDS, :HEADER_FIELDS, :RESP_PARTS

        def initialize(reader)
          @reader = reader
          @root = nil
          @path = []
          @bibl = {}
          @fields = {}
          @resp = []
          @resp_parts = []
          @text = +""
        end

        def call
          @reader.each do |node|
            case node.node_type
            when READER::TYPE_ELEMENT
              break if node.name == "body"

              open_element(node)
            when READER::TYPE_TEXT, READER::TYPE_CDATA then @text << node.value
            when READER::TYPE_END_ELEMENT then close_element(node.name)
            end
          end
          header
        end

        private

        def open_element(node)
          @root ||= node.attributes
          @text = +""
          @path << node.name unless node.empty_element?
        end

        def close_element(name)
          @path.pop
          value = @text.gsub(/\s+/, " ").strip
          @text = +""
          if name == "respStmt"
            @resp << @resp_parts.first(2).join(" — ") unless @resp_parts.empty?
            @resp_parts = []
          elsif !value.empty?
            record(name, value)
          end
        end

        def record(name, value)
          if @path.include?("respStmt") then @resp_parts << value if RESP_PARTS.include?(name)
          elsif @path.include?("monogr") && BIBL_FIELDS.include?(name) then @bibl[name] ||= value
          elsif HEADER_FIELDS.include?(name) then @fields[name] ||= value
          end
        end

        def header
          root = @root || {}
          Header.new(cts: root["cts"], lang: root["xml:lang"] || root["lang"], version: root["version"],
                     format: root["format"], release_date: @fields["releaseDate"],
                     annotation_scheme: @fields["annotationScheme"], bibl: @bibl, responsibilities: @resp)
        end
      end
      private_constant :HeaderRead

      # The body pass: <sentence> opens a passage, every <word/> adds a
      # token with its attributes verbatim.
      class Sentences
        READER = Nokogiri::XML::Reader
        NORMALIZED = %w[form lemma].freeze
        private_constant :READER, :NORMALIZED

        def initialize(reader, path)
          @reader = reader
          @path = path
          @sentences = []
          @current = nil
        end

        def call
          @reader.each do |node|
            next unless node.node_type == READER::TYPE_ELEMENT

            case node.name
            when "sentence" then start_sentence(node)
            when "word" then @current[:tokens] << word(node) if @current
            end
          end
          @sentences
        end

        private

        # A word's attributes verbatim, form and lemma NFC at the boundary.
        def word(node)
          node.attributes.to_h do |key, value|
            [key, NORMALIZED.include?(key) ? Normalize.nfc(value) : value]
          end
        end

        def start_sentence(node)
          id = node.attribute("id")
          if id.nil? || id.empty?
            raise ParseError, "#{@path}: <sentence> ##{@sentences.size + 1} (document order) has no @id — " \
                              "the sentence key the passage urn is minted from"
          end

          @current = { id: id, subdoc: node.attribute("subdoc"), tokens: [] }
          @sentences << @current
        end
      end
      private_constant :Sentences
    end
  end
end
