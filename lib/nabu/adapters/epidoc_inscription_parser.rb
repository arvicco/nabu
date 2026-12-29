# frozen_string_literal: true

require "nokogiri"

require_relative "source_read"
require_relative "celtic_leiden"
require_relative "../timeline"

module Nabu
  module Adapters
    # Parser family "epidoc-inscription": one EpiDoc TEI inscription record
    # per file — the shared edition walk and translation lane of the four
    # small museum/regional collections (IRCyr, IRT, USEP, AshLI), with each
    # collection's header dialect in a thin subclass (EfesEpidocParser for
    # the two King's College EFES corpora, UsepEpidocParser,
    # AshliEpidocParser). A sibling of IsicilyEpidocParser, whose walk this
    # mirrors (DOM over small files — the largest record is 70 KB — and the
    # CelticLeiden reading-text policy); the differences are the ones these
    # corpora force:
    #
    # == Passage = the LINE, textpart-relative
    #
    #   urn = <document-urn>[:<edition>][:<textpart-n>…][:b<k>]:<lb n>
    #
    # Line numbers restart per textpart, so the textpart @n path is part of
    # the suffix; a record with SEVERAL ingested edition divs (USEP's
    # obverse/reverse, the Cypriot-syllabary pair) prefixes each edition's
    # own @subtype (else "e<ordinal>") — single-edition records carry no
    # edition segment. The collision-triggered implicit block (:b2…, the
    # DdbdpParser P5-1 mechanism) rides along defensively. <lb break="no"/>
    # delimits like any lb (the print-margin rule; a word broken across
    # the line end is split across the two passages).
    #
    # == Language — inherited xml:lang, scoped to the edition
    #
    # A line's language is the nearest @xml:lang at or inside the edition
    # div (an ab, a textpart, a foreign stretch only when the line BREAKS
    # inside it); the root's xml:lang (the editorial language — "en" on
    # every EFES record) never reaches a line: an edition with no language
    # of its own falls back to the document language. Tags map to ISO
    # 639-3 (la→lat, en→eng…); a valid script subtag survives (xpu-Latn,
    # the Latino-Punic of Tripolitania; grc-Cprt); a malformed tag is shed,
    # never repaired (subclasses may name measured exceptions).
    #
    # == Text policy (CelticLeiden)
    #
    # - choice → corr > reg > lem > expan; expan/abbr/ex read expanded;
    #   <am> (the abbreviation mark) drops; a bare <orig> outside a choice
    #   is KEPT (the letters-only edited text).
    # - supplied prints in the Leiden brackets of its reason (lost → [ ],
    #   omitted → ⟨ ⟩: CelticLeiden::SuppliedBrackets) and counts;
    #   unclear reads through and counts; gap → "[…]"; del → ⟦…⟧;
    #   surplus → {…}; space → " ".
    # - DROP: note, bibl, figure, desc, rdg, certainty, am, head (an
    #   edition's own "Text" label, never the inscription).
    # - A self-closed <g/> contributes nothing (decorative glyph, interpunct
    #   symbol reference); a text-bearing <g> keeps its text.
    # - <l> (verse line) recurses with a word-separating space at each end;
    #   a verse line without its own <lb> stays on the line it sits in.
    # - xml:space="preserve" (EFES) or pretty-printed (USEP): whitespace
    #   between elements is word division either way; runs fold to one
    #   space at line finalization.
    #
    # == Words (the lemma layer)
    #
    # Every <w lemma=…> carrying a lemma joins its line's "words"
    # annotation as {"form", "lemma"} — EFES lemmatized its corpora inline
    # (IRCyr 13,145 lemmata, IRT 14,546, AshLI 276). A word belongs to the
    # line it STARTED on.
    #
    # == Metadata-only records and the :text fallback
    #
    # A record whose edition mints ZERO citable lines and whose whole-
    # edition extraction is empty parses to a zero-passage document marked
    # "text_layer" => "none" (the isicily/ogham precedent — the dated,
    # placed header still enters the catalog). A record that extracts real
    # text but opens no line falls back to ONE whole-edition passage under
    # the stable :text suffix.
    #
    # == Translations
    #
    # #translations returns { "eng" => [[cite, text, corresp], …], … }: one
    # entry per non-empty <p> of every served translation div of that
    # language, cited p<ordinal> continuously across the language's divs
    # (two English renderings by different editors never collide). The
    # first paragraph anchors at the primary's first line (the ETCSL
    # loose-alignment mechanism); later paragraphs carry nil. Paragraph
    # text is the whole <p> as upstream wrote it, inline notes included
    # (the isicily precedent — "justly <note>or</note> as a dream" needs
    # its alternative).
    #
    # == Header → Document#metadata
    #
    #   {"facets" => {"genre"/"material"/"object_type"/"execution" =>
    #                   {"value" => term text, "raw" => vocabulary ref}},
    #    "date" => {"not_before"/"not_after" (signed years)/"raw"/"cert"/
    #               "evidence"/"precision"},
    #    "place" => {"ancient"/"ref"/"pleiades"/"geonames"/"modern"/
    #                "region"/"country"/…},
    #    "tm"/"edh"/… concordance ids, "related" => edge targets,
    #    "text_layer" => "none" (metadata-only)}
    #
    # The keys are the MetadataDates :structured shape (date + place hash)
    # — subclasses fill them from their own header dialect.
    class EpidocInscriptionParser
      FALLBACK_SUFFIX = "text"

      DROPPED_ELEMENTS = %w[note bibl figure desc rdg certainty am head].freeze

      # ISO 639-1 → 639-3 for edition and translation tags; tags already
      # 639-3 pass through.
      LANGUAGE_MAP = {
        "la" => "lat", "en" => "eng", "it" => "ita", "de" => "deu", "fr" => "fra", "ar" => "ara",
        "he" => "heb", "el" => "ell", "ru" => "rus", "uk" => "ukr"
      }.freeze

      PRIMARY_TAG = /\A[a-z]{2,3}\z/
      SCRIPT_SUBTAG = /\A[A-Z][a-z]{3}\z/

      # The modern translation languages served as -<suffix> siblings
      # (ISO 639-3 → urn suffix). Other-language divs mint nothing.
      TRANSLATION_SUFFIXES = { "eng" => "en", "ita" => "it", "deu" => "de", "fra" => "fr", "ara" => "ar",
                               "kat" => "ka", "rus" => "ru", "ukr" => "uk" }.freeze

      # The sibling census for discovery: the served translation languages.
      Siblings = Data.define(:translations)

      Line = Data.define(:urn_suffix, :text, :language, :annotations)
      private_constant :Line

      # The record's id (the urn tail) for +path+ — the file basename,
      # downcased; subclasses whose files name themselves differently
      # override.
      def self.record_id(path)
        File.basename(path, ".xml").downcase
      end

      # +urn_prefix+ is "urn:nabu:<slug>:".
      def initialize(urn_prefix:)
        @urn_prefix = urn_prefix
      end

      attr_reader :urn_prefix

      # Parse one record into its base Nabu::Document (edition lines +
      # header metadata). Zero citable lines → the metadata-only document.
      def parse(path, urn:)
        doc = read_xml(path)
        validate_identity!(path, urn: urn)
        editions = edition_divs(doc)
        language = document_language(doc, editions)
        lines = extract(doc, editions, path: path, document_language: language)
        meta = header_metadata(doc)
        if placeholder_edition?(lines)
          meta["edition_note"] = lines.first.text
          lines = []
        end
        meta["text_layer"] = "none" if lines.empty?
        document = Nabu::Document.new(
          urn: urn, language: language, title: title_of(doc), canonical_path: path,
          metadata: meta, license_override: license_override(doc)
        )
        lines.each_with_index do |line, sequence|
          document << Nabu::Passage.new(urn: "#{urn}:#{line.urn_suffix}", language: line.language,
                                        text: line.text, annotations: line.annotations, sequence: sequence)
        end
        document
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      # The translation prose, { "eng" => [[cite, text, corresp], …] } (class
      # note).
      def translations(path, anchor_suffix:)
        translation_pairs(read_xml(path), anchor_suffix: anchor_suffix)
      end

      # The sibling census: which translation languages the record serves.
      # Malformed XML raises ParseError (the adapter then mints only the base
      # ref, whose parse re-raises the honest quarantine).
      def siblings(path)
        Siblings.new(translations: translation_pairs(read_xml(path), anchor_suffix: nil).keys)
      end

      # The license override for a record whose own statement differs from
      # the source's class (nil = the source class governs). Subclass hook.
      def license_override(_doc) = nil

      private

      def read_xml(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "EpiDoc inscription"), &:strict)
        doc.remove_namespaces!
        doc
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      def validate_identity!(path, urn:)
        minted = "#{@urn_prefix}#{self.class.record_id(path)}"
        return if minted == urn

        raise ParseError, "#{path}: urn mismatch: caller says #{urn.inspect}, the record mints #{minted.inspect}"
      end

      # -- hooks (subclasses refine) -----------------------------------------

      # The edition divs whose text is the record's reading, as
      # [[div, segment-or-nil]] — the segment is the urn path element
      # distinguishing editions when there are several (class note).
      def edition_divs(doc)
        segmented(doc.xpath("//body//div[@type='edition']").to_a)
      end

      def segmented(divs)
        return divs.map { |div| [div, nil] } if divs.size <= 1

        seen = Hash.new(0)
        divs.each_with_index.map do |div, index|
          segment = div["subtype"].to_s.strip
          segment = div["n"].to_s.strip if segment.empty?
          segment = "e#{index + 1}" if segment.empty? || segment.match?(/[\s:]/)
          seen[segment] += 1
          [div, seen[segment] > 1 ? "#{segment}#{seen[segment]}" : segment]
        end
      end

      # The document language: the first edition-scope language (the
      # edition div's own tag, else the first tagged element inside it),
      # "und" when none.
      def document_language(_doc, editions)
        editions.map(&:first).each do |div|
          tags = [div["lang"]] + div.xpath(".//*[@lang]").map { |node| node["lang"] }
          tags.each do |tag|
            language = normalize_language(tag)
            return language if language
          end
        end
        "und"
      end

      # The served translation divs as [[iso639-3, div], …]: every
      # translation div holding <p> children, its language the nearest
      # ancestor-or-self xml:lang.
      def translation_divs(doc)
        doc.xpath("//body//div[@type='translation'][p]").filter_map do |div|
          tag = div.xpath("ancestor-or-self::*[@lang][1]").first&.[]("lang")
          language = normalize_language(tag)
          [language, div] if TRANSLATION_SUFFIXES.key?(language)
        end
      end

      def title_of(doc)
        presence(doc.at_xpath("//titleStmt/title")&.text)
      end

      def header_metadata(_doc) = {}

      # An editor's placeholder sentence standing as the whole, lb-less
      # edition ("No text", a form's "Transcription goes here") is not
      # inscription text: the record is metadata-only and the sentence rides
      # metadata "edition_note". Subclasses name their measured phrases.
      def placeholder_phrases = []

      def placeholder_edition?(lines)
        lines.size == 1 && lines.first.urn_suffix == FALLBACK_SUFFIX &&
          placeholder_phrases.include?(lines.first.text)
      end

      # -- shared helpers ----------------------------------------------------

      # LANGUAGE_MAP over a well-formed primary subtag; a valid script
      # subtag survives; anything malformed → nil.
      def normalize_language(tag)
        tag = tag.to_s.strip
        return nil if tag.empty?

        primary, rest = tag.split("-", 2)
        return nil unless primary.match?(PRIMARY_TAG)

        mapped = LANGUAGE_MAP.fetch(primary, primary)
        rest&.match?(SCRIPT_SUBTAG) ? "#{mapped}-#{rest}" : mapped
      end

      def presence(value)
        return nil if value.nil?

        folded = CelticLeiden.fold(value.to_s)
        folded.empty? ? nil : folded
      end

      # notBefore/notAfter (or -custom twins, or a single @when, or EFES's
      # atLeast/atMost) → signed years; year 0 or an unparseable bound keeps
      # raw/cert/evidence only (the timeline counts it invalid).
      def date_from(node)
        return {} if node.nil?

        result = {}
        begin
          from = node["notBefore"] || node["notBefore-custom"] || node["atLeast"] || node["when"] ||
                 node["when-custom"]
          to = node["notAfter"] || node["notAfter-custom"] || node["atMost"] || node["when"] || node["when-custom"]
          not_before = Timeline.parse_year(from)
          not_after = Timeline.parse_year(to)
          result["not_before"] = not_before if not_before
          result["not_after"] = not_after if not_after
        rescue Timeline::InvalidYear
          nil
        end
        { "raw" => presence(node.text), "cert" => presence(node["cert"]), "evidence" => presence(node["evidence"]),
          "precision" => presence(node["precision"]) }.each { |key, value| result[key] = value if value }
        result
      end

      def facet(node, value: nil, raw: nil)
        text = presence(value || node&.text)
        return nil if text.nil?

        entry = { "value" => text }
        ref = presence(raw || node&.[]("ref"))
        entry["raw"] = ref if ref
        entry
      end

      # -- translations ------------------------------------------------------

      def translation_pairs(doc, anchor_suffix:)
        pairs = {}
        translation_divs(doc).each do |language, div|
          div.xpath("./p").each do |paragraph|
            text = presence(paragraph.text)
            next if text.nil?

            list = (pairs[language] ||= [])
            list << ["p#{list.size + 1}", text, list.empty? ? anchor_suffix : nil]
          end
        end
        pairs
      end

      # -- the edition walk ----------------------------------------------------

      def extract(_doc, editions, path:, document_language:)
        extraction = Extraction.new(path: path, document_language: document_language,
                                    normalize: method(:normalize_language))
        editions.each { |div, segment| extraction.edition(div, segment: segment) }
        extraction.lines
      end

      # Recursive-descent extraction over the ingested editions: the
      # language stack, the textpart path, the open line, the word stack,
      # the whole-edition fallback buffer.
      class Extraction
        def initialize(path:, document_language:, normalize:)
          @path = path
          @document_language = document_language
          @normalize = normalize
          @raw_lines = []
          @current = nil
          @textparts = []
          @languages = []
          @words = []
          @supplied_depth = 0
          @unclear_depth = 0
          @del_depth = 0
          @seen_suffixes = {}
          @block = 1
          @lb_ordinal = 0
          @whole = { buffer: +"", gaps: [], supplied: 0, unclear: 0, cancelled: false, language: nil }
          @brackets = CelticLeiden::SuppliedBrackets.new
        end

        def edition(node, segment:)
          @textparts = segment ? [segment] : []
          with_language(node) { node.children.each { |child| walk(child) } }
          close_line
        end

        def lines
          previous_scope = :none
          result = @raw_lines.filter_map do |line|
            text = CelticLeiden.fold(line[:buffer])
            next if CelticLeiden.gap_only?(text)

            scope = line[:textpath]
            @block = 1 if scope != previous_scope
            previous_scope = scope
            Line.new(urn_suffix: mint_suffix(line), text: text, language: line[:language],
                     annotations: annotations(line))
          end
          result.empty? ? whole_edition_fallback : result
        end

        private

        def language = @languages.last || @document_language

        def with_language(node)
          tag = @normalize.call(node["lang"])
          @languages.push(tag) if tag
          yield
        ensure
          @languages.pop if tag
        end

        def whole_edition_fallback
          text = CelticLeiden.fold(@whole[:buffer])
          return [] if CelticLeiden.gap_only?(text)

          leiden = CelticLeiden.leiden_annotations(gaps: @whole[:gaps], supplied: @whole[:supplied],
                                                   unclear: @whole[:unclear], cancelled: @whole[:cancelled])
          [Line.new(urn_suffix: FALLBACK_SUFFIX, text: text, language: @whole[:language] || @document_language,
                    annotations: leiden.empty? ? {} : { "leiden" => leiden })]
        end

        def walk(node)
          return emit(node.text) if node.text?
          return unless node.element?

          name = node.name
          return if DROPPED_ELEMENTS.include?(name)

          with_language(node) { dispatch(node, name) }
        end

        def dispatch(node, name)
          case name
          when "div" then division(node)
          when "choice" then choice(node)
          when "lb" then line_break(node)
          when "gap" then gap(node)
          when "space" then emit(" ")
          when "l" then verse_line(node)
          when "w" then word(node)
          when "supplied" then supplied(node)
          when "unclear" then counted(node, :unclear)
          when "del" then wrapped(node, CelticLeiden::CANCELLATION_OPEN, CelticLeiden::CANCELLATION_CLOSE)
          when "surplus" then wrapped(node, CelticLeiden::SURPLUS_OPEN, CelticLeiden::SURPLUS_CLOSE)
          else recurse(node)
          end
        end

        def recurse(node)
          node.children.each { |child| walk(child) }
        end

        def emit(text)
          return if text.empty?

          @brackets.append(text, @current&.[](:buffer), @whole[:buffer])
          @whole[:language] ||= language unless text.strip.empty?
          @words.last[:form] << text unless @words.empty?
          count_certainty(text)
        end

        def count_certainty(text)
          return if @supplied_depth.zero? && @unclear_depth.zero?

          count = CelticLeiden.grapheme_count(text)
          if @supplied_depth.positive?
            @whole[:supplied] += count
            @current[:supplied] += count if @current
          end
          return unless @unclear_depth.positive?

          @whole[:unclear] += count
          @current[:unclear] += count if @current
        end

        def division(node)
          return recurse(node) unless node["type"] == "textpart"

          n = node["n"].to_s.strip
          n = node["subtype"].to_s.strip if n.empty?
          close_line
          @textparts.push(n.empty? ? "tp#{textpart_ordinal}" : n.tr(" :", "_"))
          @block = 1
          recurse(node)
          close_line
          @textparts.pop
          @block = 1
        end

        def textpart_ordinal
          @textpart_ordinal = (@textpart_ordinal || 0) + 1
        end

        # A line missing its @n takes its document-order ordinal, marked
        # "numbering" => "document-order" (never silent).
        def line_break(node)
          @lb_ordinal += 1
          n = node["n"].to_s.strip
          close_line
          @current = {
            n: n.empty? ? @lb_ordinal.to_s : n.tr(" :", "_"), fallback_numbered: n.empty?,
            textpath: @textparts.dup, buffer: +"", words: [], gaps: [],
            supplied: 0, unclear: 0, cancelled: @del_depth.positive?, language: language
          }
          @raw_lines << @current
        end

        def close_line
          @current = nil
        end

        def verse_line(node)
          emit(" ")
          recurse(node)
          emit(" ")
        end

        def gap(node)
          annotation = CelticLeiden.gap_annotation(node)
          @whole[:gaps] << annotation
          @current[:gaps] << annotation if @current
          marker(CelticLeiden::GAP_MARKER)
        end

        def marker(text)
          @whole[:buffer] << text
          @current[:buffer] << text if @current
          @words.last[:form] << text unless @words.empty?
        end

        def supplied(node)
          @brackets.enter(node)
          counted(node, :supplied)
          @brackets.leave(@current&.[](:buffer), @whole[:buffer])
        end

        def counted(node, kind)
          variable = kind == :supplied ? :@supplied_depth : :@unclear_depth
          instance_variable_set(variable, instance_variable_get(variable) + 1)
          recurse(node)
          instance_variable_set(variable, instance_variable_get(variable) - 1)
        end

        def wrapped(node, open, close)
          cancelling = open == CelticLeiden::CANCELLATION_OPEN
          if cancelling
            @del_depth += 1
            @whole[:cancelled] = true
            @current[:cancelled] = true if @current
          end
          marker(open)
          recurse(node)
          marker(close)
          @del_depth -= 1 if cancelling
        end

        def choice(node)
          branch = CelticLeiden.choice_branch(node)
          walk(branch) if branch
        end

        def word(node)
          record = { lemma: node["lemma"].to_s.strip, form: +"", line: @current }
          @words.push(record)
          recurse(node)
          @words.pop
          line = record[:line] || @current
          form = CelticLeiden.fold(record[:form])
          return if line.nil? || form.empty? || record[:lemma].empty?

          line[:words] << { "form" => form, "lemma" => Normalize.nfc(record[:lemma]) }
        end

        def mint_suffix(line)
          loop do
            block = @block > 1 ? ["b#{@block}"] : []
            suffix = (line[:textpath] + block + [line[:n]]).join(":")
            unless @seen_suffixes.key?(suffix)
              @seen_suffixes[suffix] = true
              return suffix
            end
            @block += 1
          end
        end

        def annotations(line)
          result = {}
          leiden = CelticLeiden.leiden_annotations(gaps: line[:gaps], supplied: line[:supplied],
                                                   unclear: line[:unclear], cancelled: line[:cancelled])
          result["leiden"] = leiden unless leiden.empty?
          result["words"] = line[:words] unless line[:words].empty?
          result["numbering"] = "document-order" if line[:fallback_numbered]
          result
        end
      end
      private_constant :Extraction
    end
  end
end
