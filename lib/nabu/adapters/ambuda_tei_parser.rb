# frozen_string_literal: true

require_relative "streaming_tei_parser"

module Nabu
  module Adapters
    # The ambuda-tei parser family: the body of ONE text of Ambuda's TEI
    # export (ambuda.org, the 2026-05-12 build of ambuda-xml.zip — 344 TEI
    # files, Devanāgarī throughout). Census of the whole export:
    #
    # - the reading units are <lg> of <l> (109,226 verse groups, 237,833
    #   lines), <p> (2,943 prose blocks) and the printed furniture of the
    #   edition — <title>/<subtitle> in the body (the print's own title
    #   lines, "॥ श्रीः ॥"), <head> (section headings) and <trailer> (418
    #   colophons, "॥ पवनाष्टकं समाप्तम् ॥");
    # - <div n> nests sections (the MBh's "1.1", a play's acts "1"), and
    #   most units carry their own @n — often already the full address
    #   ("1.1.0" inside div "1.1"; a play's "1.lg3"/"2.p31"), sometimes the
    #   local number only ("1" in a stotra, "p1" for prose);
    # - drama: <sp> wraps a <speaker> and the speech's lg/p units; <stage>
    #   directions sit inline in the text; Prakrit speech is a
    #   <choice type="chaya"> of <seg xml:lang="pra"> (what the character
    #   says) and <seg xml:lang="sa"> (the edition's Sanskrit rendering);
    # - the proofreaders' layers: <choice><sic>/<corr> (115/118),
    #   <subst><del>/<add> (60 — the print's own "(deleted) [added]"
    #   emendation, brackets in the text), lone <add>, <supplied>,
    #   <unclear>, <ellipsis>; <pb n> (79 files) the printed page;
    # - <note> footnotes (621, the print's apparatus) with their
    #   <ref type="noteAnchor"> markers inside the words.
    #
    # == The passage grain (the declared rule)
    #
    # One passage per reading unit (lg, p, head, trailer, title, subtitle),
    # in document order. Citation: the unit's @n when it already begins
    # with the enclosing div path (MBh 1.1.0 in div 1.1; a play's 1.lg3 in
    # act 1), else div-path + "." + @n (kumārasaṃbhava's 1.1 is its own
    # n; a bare stotra's 5 stays 5); a unit without @n takes its kind and
    # a document-wide ordinal ("p3", "lg7"). A div with no @n, or upstream's
    # whole-text wrapper n="all", adds no level. A unit opening inside
    # another (rare) is part of the outer one. Repeated citations take the
    # house :b2 suffix in document order.
    #
    # == Text and layers
    #
    # The reading text is the one Ambuda's own plain-text export reads:
    # corr over sic, add over del, supplied/unclear/ellipsis/quote/stage
    # verbatim, verse lines joined with a space. The other halves ride as
    # annotations, never text: "corrections" [{sic, corr}] / [{del, add}].
    # Notes and their anchors drop (editorial apparatus). In a chāyā
    # choice the Prakrit is the text and the passage's language is pra;
    # the Sanskrit rendering rides as "chaya". The speaker rides as
    # "speaker", the printed page the unit starts on as "page".
    class AmbudaTeiParser < StreamingTeiParser
      UNIT_ELEMENTS = %w[lg p head trailer title subtitle].freeze
      WHOLE_TEXT_DIV = "all"

      Unit = Data.define(:citation, :text, :language, :annotations)

      # +language+ is the document language (san-Deva); a chāyā passage
      # carries pra.
      def parse(source, urn:, language:, title:, metadata: {}, license_override: nil, canonical_path: nil)
        path = resolve_canonical_path(source, canonical_path)
        units = disambiguate_collisions(extract(source, path: path))
        build(units, urn: urn, language: language, title: title, path: path,
                     metadata: metadata, license_override: license_override)
      end

      private

      def extraction_class = Extraction

      def build(units, urn:, language:, title:, path:, metadata:, license_override:)
        document = Document.new(urn: urn, language: language, title: title, canonical_path: path,
                                metadata: metadata, license_override: license_override)
        units.each_with_index do |unit, sequence|
          document << Passage.new(urn: "#{urn}:#{unit.citation}", language: unit.language || language,
                                  text: unit.text, annotations: unit.annotations, sequence: sequence)
        end
        raise ParseError, "#{path}: #{no_passages_message}" if document.empty?

        document
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # The body walk.
      class Extraction < StreamingTeiParser::Walker
        DROPPED = %w[note ref del sic].freeze
        SPACERS = %w[l lb].freeze
        PRAKRIT = "pra"

        def initialize(reader:, path:)
          super
          @in_body = false
          @divs = []           # the open divs' path components (nil = no level)
          @unit = nil          # the open unit
          @unit_depth = nil    # reader depth of the open unit's element
          @drop_depth = nil
          @drop = nil          # { name:, text: } of the dropped subtree being read
          @speaker = nil       # the open sp's speaker
          @in_speaker = false
          @page = nil
          @chaya = nil         # :main / :rendering inside a chāyā choice seg
          @in_chaya_choice = false
          @element_only = 0    # open subst/choice: their inter-element whitespace is layout
          @pending_sic = nil
          @corr = nil          # the corr reading being read after its sic
          @add = nil           # the add reading being read after its del
          @ordinals = Hash.new(0)
          @units = []
        end

        def call
          @reader.each { |node| process(node) }
          @units
        end

        private

        def start_element(node)
          name = local_name(node)
          return @in_body = true if name == "body"
          return unless @in_body
          return if dropping?

          empty = node.empty_element?
          case name
          when "div" then @divs.push(div_component(node.attribute("n"))) unless empty
          when "sp" then @speaker = nil
          when "speaker" then start_speaker(empty)
          when "pb" then @page = presence(node.attribute("n").to_s)
          when "choice" then start_choice(node, empty)
          when "subst" then @element_only += 1 unless empty
          when "seg" then start_seg(node)
          when "add" then @add = +"" unless empty
          when *DROPPED then start_drop(node, name, empty)
          when *UNIT_ELEMENTS then start_unit(node, name, empty)
          end
          append(" ") if SPACERS.include?(name)
        end

        def end_element(node)
          name = local_name(node)
          return @in_body = false if name == "body"
          return unless @in_body
          return finish_drop(node) if dropping?

          case name
          when "div" then @divs.pop
          when "sp" then @speaker = nil
          when "speaker" then @in_speaker = false
          when "choice"
            @in_chaya_choice = false
            @element_only -= 1
          when "subst" then @element_only -= 1
          when "seg" then @chaya = nil
          when "corr" then pair_correction
          when "add" then pair_addition
          when "l" then append(" ")
          when *UNIT_ELEMENTS then finish_unit(node)
          end
        end

        def text_node(node)
          return unless @in_body

          value = node.value.to_s
          return @drop[:text] << value if dropping?
          return if @element_only.positive? && value.strip.empty?
          return @speaker = "#{@speaker}#{value}" if @in_speaker
          return if @unit.nil?

          if @chaya == :rendering
            @unit[:chaya].last << value
          else
            @corr << value if @corr
            @add << value if @add
            append(value)
          end
        end

        # -- structure -----------------------------------------------------

        def div_component(raw)
          n = presence(raw.to_s.strip)
          n == WHOLE_TEXT_DIV ? nil : n
        end

        def div_path = @divs.compact.join(".")

        def start_speaker(empty)
          @speaker = +""
          @in_speaker = !empty
        end

        def start_unit(node, name, empty)
          return if @unit # a unit inside a unit is part of the outer one
          return if empty

          @unit = { citation: citation_for(node, name), text: +"", language: nil, chaya: [],
                    corrections: [], page: @page }
          @unit_depth = node.depth
        end

        def citation_for(node, name)
          n = presence(node.attribute("n").to_s.strip)
          unless n
            @ordinals[name] += 1
            n = "#{name}#{@ordinals[name]}"
          end
          prefix = div_path
          return n if prefix.empty? || n.start_with?("#{prefix}.")

          "#{prefix}.#{n}"
        end

        def finish_unit(node)
          return unless @unit && node.depth == @unit_depth

          unit = @unit
          @unit = nil
          @unit_depth = nil
          text = flatten(unit[:text])
          return if text.nil?

          @units << AmbudaTeiParser::Unit.new(citation: unit[:citation], text: Normalize.nfc(text),
                                              language: unit[:language], annotations: annotations(unit))
        end

        def annotations(unit)
          out = {}
          out["speaker"] = Normalize.nfc(flatten(@speaker)) if @speaker && flatten(@speaker)
          out["page"] = unit[:page] if unit[:page]
          chaya = unit[:chaya].filter_map { |seg| flatten(seg) }
          out["chaya"] = Normalize.nfc(chaya.join(" ")) unless chaya.empty?
          out["corrections"] = unit[:corrections] unless unit[:corrections].empty?
          out
        end

        def append(value)
          @unit[:text] << value if @unit
        end

        # -- the chāyā choice ---------------------------------------------

        def start_choice(node, empty)
          return if empty

          @element_only += 1
          @in_chaya_choice = node.attribute("type") == "chaya"
        end

        def start_seg(node)
          return unless @in_chaya_choice && @unit

          lang = node.attribute("xml:lang").to_s
          if lang.start_with?(PRAKRIT)
            @chaya = :main
            @unit[:language] = PRAKRIT
          else
            @chaya = :rendering
            @unit[:chaya] << +""
          end
        end

        # -- the dropped layers --------------------------------------------

        def start_drop(node, name, empty)
          return if empty

          @drop_depth = node.depth
          @drop = { name: name, text: +"" }
        end

        def finish_drop(node)
          return unless node.depth == @drop_depth

          drop = @drop
          @drop_depth = nil
          @drop = nil
          record_dropped(drop)
        end

        # A sic waits for its corr; a del is recorded at once (its add, when
        # in a subst, follows and pairs). Notes and anchors leave no trace.
        def record_dropped(drop)
          return unless @unit

          reading = flatten(drop[:text])
          case drop[:name]
          when "sic"
            @pending_sic = reading
            @corr = +""
          when "del"
            @unit[:corrections] << { "del" => Normalize.nfc(reading.to_s) }
          end
        end

        def pair_correction
          return unless @unit && @corr

          @unit[:corrections] << { "sic" => Normalize.nfc(@pending_sic.to_s),
                                   "corr" => Normalize.nfc(flatten(@corr).to_s) }
          @corr = nil
          @pending_sic = nil
        end

        # An add right after a recorded del completes that pair; a lone add
        # is simply text.
        def pair_addition
          reading = flatten(@add)
          @add = nil
          return unless @unit

          last = @unit[:corrections].last
          return unless last&.key?("del") && !last.key?("add")

          last["add"] = Normalize.nfc(reading.to_s)
        end
      end
    end
  end
end
