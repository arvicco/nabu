# frozen_string_literal: true

require "nokogiri"

require_relative "source_read"
require_relative "celtic_leiden"
require_relative "../timeline"
require_relative "../normalize"

module Nabu
  module Adapters
    # Parser family "edb-epidoc": one EDB (Epigraphic Database Bari;
    # edb.uniba.it) EpiDoc record from the project's Zenodo data release —
    # the inscriptions by Christians of Rome, 3rd–8th century, most of them
    # the Inscriptiones Christianae Urbis Romae, nova series (ICVR I–X). A
    # sibling of EdrEpidocParser (same EAGLE-era auto-converter template,
    # same CelticLeiden reading-text policy), kept standalone because the
    # EDB dialect differs in identity, licence, language tagging, header
    # layers and symbol markup. DOM-based deliberately: 40,760 records,
    # all under 10 KB (the >5 MB Reader rule never engages).
    #
    # == Content shape (full-zip census, 2026-11-29, Zenodo record 3575485)
    #
    #   div[@type="edition" @xml:lang] > (div[@type="textpart" @n])? > ab >
    #     lb[@n]/expan/abbr/ex/gap/supplied/unclear/choice/corr/sic/
    #     certainty/g/hi/del/surplus/note
    #
    # That element list is the CLOSED corpus-wide set. Every record has
    # exactly ONE edition div; every <lb> is a direct child of its <ab>
    # and carries a purely numeric @n, and every <ab> opens with one (no
    # text before the first line); the 48 textpart divs all carry @n.
    # bibliography is mined (below); apparatus (3,881 filled) and the XML
    # comment before the edition — upstream's own plain-text Leiden
    # rendering of the same reading — are never read.
    #
    # == Passage = the LINE; upstream numbers, textpart-relative
    #
    #   urn = <document-urn>[:<textpart-n>]:<lb n>[:b<k>]
    #
    # The EDR convention verbatim: line numbers restart per textpart, so
    # the textpart @n joins the suffix; a repeated (scope, n) pair takes
    # the house :b2 positional disambiguator (zero censused — guarded);
    # <lb break="no"> delimits like any lb (the print-margin rule — the
    # word stays split across the two line passages, "A / n / na / li").
    #
    # == Citability: letters required
    #
    # A line is citable only when, gap markers removed, it still carries a
    # letter or digit ("------" lost-line strokes and "[…][…]" are
    # notation). Zero citable lines → ONE whole-inscription passage under
    # the stable :text suffix (the EDR/EDH fallback; 20 at the full-zip
    # parse); an edition with nothing extractable at all is a
    # METADATA-ONLY document ("text_layer" => "none"), catalogued with
    # zero passages (1: EDB34293, a lone certainty milestone).
    #
    # == Text policy (CelticLeiden + the EDB dialect)
    #
    # - choice → corr > sic (1,864 choices, all but one corr-only).
    # - expan reads abbr+ex expanded ("dep(ositio)" reads "depositio").
    # - supplied (in Leiden brackets: SuppliedBrackets)/unclear read through and count; gap → "[…]" with
    #   reason/quantity/extent/unit riding annotations; del → ⟦…⟧ +
    #   cancelled; surplus → {…}; hi (rend="ligature") keeps its text.
    # - <g type="descriptive">avis cum palma</g> (12,054) is the EDITOR'S
    #   Latin description of a carved symbol — a dove, a palm, the
    #   monogram of Christ — not letters on the stone. It reads in Leiden
    #   double parentheses, "((avis cum palma))", exactly as upstream's own
    #   plain-text rendering writes it, and the description joins the
    #   document's "symbols" list. A self-closed <g type="…"/> (one record:
    #   type="Epifania", upstream's "((:Epifania))" label) contributes no
    #   text. 3,281 editions are symbols between lacunae only; with the
    #   (( )) reading they stay citable lines.
    # - DROP: note (5, all "sic"), head (the "Text" label), certainty.
    # - Whitespace runs fold to one space at line finalization, NFC (691
    #   editions arrive non-NFC — decomposed Greek accents; the fold is the
    #   adapter-boundary normalization, nothing else is touched). Upstream
    #   residue is kept as written: an unbalanced "((ancora" in EDB36102,
    #   the "᾿Ι" spacing-psili capitals of the Greek records, and the
    #   double-encoded Greek of 8 decoration labels ("Monogr. á¼¸Î·…").
    #
    # == Language: the EDITION div's xml:lang
    #
    # The root <TEI xml:lang="English"> is template boilerplate on every
    # record. The edition div's tag is the curated claim: la 36,789 → lat,
    # grc 3,445 → grc, and "la, grc" 526 — a BILINGUAL tag, which leads
    # with lat (the first declared language) and records both codes in
    # "edition_languages". Per passage, a line carrying Greek codepoints
    # is tagged grc (the EDH/EDR script rule). DECLARED residue: the
    # "la, grc" set mixes genuine bilinguals (267 with both scripts) with
    # Latin written in Greek letters ("Στερκορι ιν πακε" = stercori in
    # pace; most of the 222 Greek-script-only ones) — upstream does not say
    # which line is which language, so the script rule tags those Greek-
    # letter Latin lines grc rather than guessing.
    #
    # == Header layers → Document#metadata
    #
    #   {"facets" => {"genre" (textClass term)/"material"/"object_type"/
    #                 "decoration"/"execution"/"metre" (the EAGLE terms,
    #                 "value"/"ref" — or "values"/"refs" when a record
    #                 repeats the element)},
    #    "genre"/"metre" (the same two terms flat — the kind fold's input),
    #    "place" => {"ancient" => "Rome", "ref" => the Trismegistos place
    #                URI} (origPlace — "Rome" on every record),
    #    "findspot" (the locus from the title, "Inscription from Rome,
    #                <locus> - <ICVR>": the catacomb, basilica or area —
    #                94 distinct on 35,847 records; 4,913 titles name
    #                none),
    #    "repository"/"repository_settlement" (msIdentifier — the PRESENT
    #                location, often the catacomb itself; a string, or an
    #                array for the 48 altIdentifier records),
    #    "date" => {"not_before"/"not_after" (signed years from the Julian
    #               notBefore-custom/notAfter-custom attrs)/"raw"},
    #    "dimensions" (height/width/depth + unit, filled only),
    #    "hand"/"letter_height" (handNote text + its <height> attrs),
    #    "symbols" (the <g> descriptions, deduplicated),
    #    "edition_languages" (bilingual tag only),
    #    "icvr" (the ICVR concordance bibls), "bibliography" (every <bibl>
    #               verbatim — the non-ICVR entries are EDB's internal
    #               bibliography numbers, "71, 1770", kept as written),
    #    "tm_nr" (idno type="TM" — 39,984 filled / 776 empty),
    #    "uri" (the record's edb.uniba.it page), "editors" (revisionDesc
    #               change/@who, deduplicated)}
    #   — only non-empty keys (honest sparsity).
    #
    # == Identity + licence pin
    #
    # <idno type="localID"><n></idno> (a bare integer, 1–42024) mints
    # urn:nabu:edb:<n>; the caller-supplied urn — the adapter mints it from
    # the filename, EDB<n>.xml — must equal the in-file minting (drift →
    # ParseError; zero mismatches censused). Every record's <licence>
    # states CC BY-NC-SA 3.0 Unported (uniform across all 40,760); parse
    # RE-VERIFIES it per document and quarantines drift, so a re-release
    # changing the in-file terms is noticed, not silently ingested.
    class EdbEpidocParser
      URN_PREFIX = "urn:nabu:edb:"

      FALLBACK_SUFFIX = "text"

      # The uniform in-file licence statement + its target (class note).
      LICENCE_PIN = "Creative Commons Attribution-NonCommercial-ShareAlike 3.0 Unported"
      LICENCE_TARGET = "http://creativecommons.org/licenses/by-nc-sa/3.0/"

      DROPPED_ELEMENTS = %w[note head certainty].freeze

      LANGUAGE_MAP = { "la" => "lat", "grc" => "grc" }.freeze

      # Every title opens with this; the findspot locus follows a comma.
      TITLE_PREFIX = "Inscription from Rome"

      # Symbol descriptions read in Leiden double parentheses (class note).
      SYMBOL_OPEN = "(("
      SYMBOL_CLOSE = "))"

      # Facet name → xpath under the de-namespaced document.
      FACET_SOURCES = {
        "genre" => "//profileDesc//textClass//term",
        "material" => "//physDesc//material",
        "object_type" => "//physDesc//objectType",
        "decoration" => "//physDesc//rs[@type='decoration']",
        "execution" => "//physDesc//rs[@type='execution']",
        "metre" => "//physDesc//rs[@type='metre']"
      }.freeze

      ICVR = /\AICVR\b/

      Line = Data.define(:suffix_base, :text, :gaps, :supplied, :unclear, :cancelled)
      private_constant :Line

      # Parse one record file into a Nabu::Document.
      def parse(path, urn:)
        doc = read_xml(path)
        validate_identity!(doc, path: path, urn: urn)
        verify_licence!(doc, path: path)
        edition = doc.at_xpath("//div[@type='edition']") or
          raise ParseError, "#{path}: no div[@type=\"edition\"] found"
        build_document(edition, doc, path: path, urn: urn)
      rescue ValidationError => e
        raise ParseError, "#{path}: #{e.message}"
      end

      private

      def read_xml(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "EDB record"), &:strict)
        doc.remove_namespaces!
        doc
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # -- identity + licence ---------------------------------------------------

      def validate_identity!(doc, path:, urn:)
        local_id = doc.at_xpath("//publicationStmt/idno[@type='localID']")&.text.to_s.strip
        unless local_id.match?(/\A\d+\z/)
          raise ParseError, "#{path}: <idno type=\"localID\"> is not an EDB number (#{local_id.inspect})"
        end

        minted = "#{URN_PREFIX}#{local_id}"
        return if minted == urn

        raise ParseError, "#{path}: urn mismatch: caller says #{urn.inspect}, " \
                          "<idno type=\"localID\"> #{local_id.inspect} mints #{minted.inspect}"
      end

      def verify_licence!(doc, path:)
        licence = doc.at_xpath("//publicationStmt//licence")
        return if licence&.text&.include?(LICENCE_PIN) && licence["target"] == LICENCE_TARGET

        raise ParseError, "#{path}: <licence> drifted from the EDB pin " \
                          "(got #{licence&.text.to_s.strip.inspect}); re-verify upstream terms before ingesting"
      end

      # -- language -------------------------------------------------------------

      # The edition div's xml:lang, split on the bilingual tag's comma
      # (class note) → ordered ISO 639-3 codes; [] when absent.
      def edition_languages(edition)
        edition["lang"].to_s.split(/[\s,]+/).reject(&:empty?).map do |tag|
          tag = tag.downcase
          LANGUAGE_MAP.fetch(tag) { tag.match?(/\A[a-z]{3}\z/) ? tag : "und" }
        end.uniq
      end

      def passage_language(text, language)
        text.match?(/\p{Greek}/) ? "grc" : language
      end

      # -- document assembly ----------------------------------------------------

      def build_document(edition, doc, path:, urn:)
        languages = edition_languages(edition)
        language = languages.first || "und"
        extraction = Extraction.new
        extraction.edition(edition)
        lines = citable_lines(extraction)
        lines = [fallback_line(extraction)].compact if lines.empty?
        document = Nabu::Document.new(
          urn: urn, language: language, title: presence(doc.at_xpath("//titleStmt/title")&.text),
          canonical_path: path,
          metadata: metadata(doc, text_layer: !lines.empty?, languages: languages, symbols: extraction.symbols)
        )
        lines.each_with_index do |(suffix, text, annotations), sequence|
          document << Nabu::Passage.new(
            urn: "#{urn}:#{suffix}", language: passage_language(text, language),
            text: text, annotations: annotations, sequence: sequence
          )
        end
        document
      end

      def citable_lines(extraction)
        seen = Hash.new(0)
        extraction.lines.filter_map do |line|
          next unless citable?(line.text)

          count = (seen[line.suffix_base] += 1)
          suffix = count == 1 ? line.suffix_base : "#{line.suffix_base}:b#{count}"
          [suffix, line.text, annotations_for(line)]
        end
      end

      def citable?(text)
        text.gsub(CelticLeiden::GAP_MARKER, "").match?(/[\p{L}\p{N}]/)
      end

      def fallback_line(extraction)
        lines = extraction.lines
        text = lines.map(&:text).reject(&:empty?).join(" ")
        return nil if text.empty?

        leiden = CelticLeiden.leiden_annotations(
          gaps: lines.flat_map(&:gaps), supplied: lines.sum(&:supplied),
          unclear: lines.sum(&:unclear), cancelled: lines.any?(&:cancelled)
        )
        [FALLBACK_SUFFIX, text, leiden.empty? ? {} : { "leiden" => leiden }]
      end

      def annotations_for(line)
        leiden = CelticLeiden.leiden_annotations(
          gaps: line.gaps, supplied: line.supplied, unclear: line.unclear, cancelled: line.cancelled
        )
        leiden.empty? ? {} : { "leiden" => leiden }
      end

      # -- header → metadata ----------------------------------------------------

      def metadata(doc, text_layer:, languages:, symbols:)
        result = {}
        result["text_layer"] = "none" unless text_layer
        result["edition_languages"] = languages if languages.size > 1
        facets = build_facets(doc)
        result["facets"] = facets unless facets.empty?
        %w[genre metre].each do |facet|
          value = facets.dig(facet, "value") || facets.dig(facet, "values")&.first
          result[facet] = value if value
        end
        place = place_of(doc)
        result["place"] = place if place
        findspot = findspot_of(doc)
        result["findspot"] = findspot if findspot
        add_list(result, "repository", doc.xpath("//msIdentifier//repository"))
        add_list(result, "repository_settlement", doc.xpath("//msIdentifier//settlement/placeName"))
        date = extract_date(doc)
        result["date"] = date unless date.empty?
        dimensions = dimensions_of(doc)
        result["dimensions"] = dimensions if dimensions
        add_hand(result, doc)
        result["symbols"] = symbols unless symbols.empty?
        add_bibliography(result, doc)
        { "tm_nr" => "//publicationStmt/idno[@type='TM']",
          "uri" => "//publicationStmt/idno[@type='URI']" }.each do |key, xpath|
          value = presence(doc.at_xpath(xpath)&.text)
          result[key] = value if value
        end
        editors = doc.xpath("//revisionDesc/change/@who").filter_map { |who| presence(who.value) }.uniq
        result["editors"] = editors unless editors.empty?
        result
      end

      # One entry per facet: the singular {"value", "ref"} shape, or
      # {"values", "refs"} when the record repeats the element.
      def build_facets(doc)
        FACET_SOURCES.each_with_object({}) do |(facet, xpath), facets|
          nodes = doc.xpath(xpath).select { |node| presence(node.text) }
          next if nodes.empty?

          values = nodes.map { |node| presence(node.text) }
          refs = nodes.filter_map { |node| presence(node["ref"]) }
          facets[facet] =
            if nodes.size == 1
              { "value" => values.first }.tap { |entry| entry["ref"] = refs.first if refs.any? }
            else
              { "values" => values }.tap { |entry| entry["refs"] = refs.uniq if refs.any? }
            end
        end
      end

      def place_of(doc)
        node = doc.at_xpath("//origin/origPlace/placeName") or return nil
        name = presence(node.text) or return nil

        place = { "ancient" => name }
        ref = presence(node["ref"])
        place["ref"] = ref if ref
        place
      end

      # "Inscription from Rome, Coem. Praetextati - ICVR V, 13931" →
      # "Coem. Praetextati" (class note); nil when the title names no locus.
      def findspot_of(doc)
        title = presence(doc.at_xpath("//titleStmt/title")&.text) or return nil
        rest = title.delete_prefix(TITLE_PREFIX)
        return nil if rest == title || !rest.start_with?(",")

        presence(rest.delete_prefix(",").split(" - ", 2).first)
      end

      def add_list(result, key, nodes)
        values = nodes.filter_map { |node| presence(node.text) }
        return if values.empty?

        result[key] = values.size == 1 ? values.first : values
      end

      def extract_date(doc)
        node = doc.at_xpath("//origin/origDate") or return {}
        result = {}
        begin
          not_before = Timeline.parse_year(node["notBefore-custom"])
          not_after = Timeline.parse_year(node["notAfter-custom"])
          result["not_before"] = not_before if not_before
          result["not_after"] = not_after if not_after
        rescue Timeline::InvalidYear
          result = {} # bounds dropped; raw still recorded below
        end
        raw = presence(node.text)
        result["raw"] = raw if raw
        result
      end

      def dimensions_of(doc)
        node = doc.at_xpath("//supportDesc//dimensions") or return nil
        result = %w[height width depth].each_with_object({}) do |axis, dims|
          value = presence(node.at_xpath(axis)&.text)
          dims[axis] = value if value
        end
        return nil if result.empty?

        unit = presence(node["unit"])
        result["unit"] = unit if unit
        result
      end

      # handNote's own text (the letter style — "Ostriana", "Onciale") and
      # its <height> attrs (the letter height), first filled note.
      def add_hand(result, doc)
        notes = doc.xpath("//handDesc/handNote").map { |note| hand_of(note) }
        hand, attrs = notes.find { |text, heights| text || !heights.empty? }
        result["hand"] = hand if hand
        result["letter_height"] = attrs.sort.to_h if attrs && !attrs.empty?
      end

      def hand_of(note)
        height = note.at_xpath("height")
        attrs = height ? height.attributes.transform_values(&:value).reject { |_, v| v.strip.empty? } : {}
        [presence(note.xpath("text()").map(&:text).join), attrs]
      end

      def add_bibliography(result, doc)
        bibls = doc.xpath("//div[@type='bibliography']//bibl").filter_map { |bibl| presence(bibl.text) }
        return if bibls.empty?

        icvr = bibls.grep(ICVR)
        result["icvr"] = icvr unless icvr.empty?
        result["bibliography"] = bibls
      end

      def presence(value)
        return nil if value.nil?

        folded = CelticLeiden.fold(value.to_s)
        folded.empty? ? nil : folded
      end

      # Recursive-descent extraction over the one edition div: upstream
      # <lb n> lines, the textpart @n path, the CelticLeiden counters, the
      # symbol descriptions. ALL lines are kept here (citability is the
      # caller's cut — the :text fallback needs the notation lines too).
      class Extraction
        attr_reader :lines, :symbols

        def initialize
          @raw_lines = []
          @brackets = CelticLeiden::SuppliedBrackets.new
          @current = nil
          @path = []
          @supplied_depth = 0
          @unclear_depth = 0
          @del_depth = 0
          @symbols = []
          @lines = nil
        end

        def edition(node)
          node.element_children.each { |child| walk(child) }
          @current = nil
          @lines = @raw_lines.map do |line|
            Line.new(
              suffix_base: line[:suffix_base], text: CelticLeiden.fold(line[:buffer]),
              gaps: line[:gaps], supplied: line[:supplied],
              unclear: line[:unclear], cancelled: line[:cancelled]
            )
          end
        end

        private

        def walk(node)
          return emit(node.text) if node.text?
          return unless node.element?

          name = node.name
          return if EdbEpidocParser::DROPPED_ELEMENTS.include?(name)

          case name
          when "div" then division(node)
          when "choice" then choice(node)
          when "lb" then start_line(node)
          when "gap" then gap(node)
          when "g" then symbol(node)
          when "supplied" then supplied(node)
          when "unclear" then counted(node, :@unclear_depth)
          when "del" then wrapped(node, CelticLeiden::CANCELLATION_OPEN, CelticLeiden::CANCELLATION_CLOSE)
          when "surplus" then wrapped(node, CelticLeiden::SURPLUS_OPEN, CelticLeiden::SURPLUS_CLOSE)
          else recurse(node)
          end
        end

        def recurse(node)
          node.children.each { |child| walk(child) }
        end

        def start_line(node)
          n = node["n"].to_s.strip
          raise ParseError, "<lb> without @n (censused zero corpus-wide)" if n.empty?

          @current = {
            suffix_base: (@path + [n]).join(":"), buffer: +"",
            gaps: [], supplied: 0, unclear: 0, cancelled: @del_depth.positive?
          }
          @raw_lines << @current
        end

        # Text before the first <lb> is template whitespace (censused: no
        # <ab> carries any) — not emitted anywhere.
        def emit(text)
          return if @current.nil? || text.empty?

          @brackets.append(text, @current[:buffer])
          count_certainty(text)
        end

        def emit_marker(marker)
          @current[:buffer] << marker if @current
        end

        def count_certainty(text)
          return if @supplied_depth.zero? && @unclear_depth.zero?

          count = CelticLeiden.grapheme_count(text)
          @current[:supplied] += count if @supplied_depth.positive?
          @current[:unclear] += count if @unclear_depth.positive?
        end

        def division(node)
          return recurse(node) unless node["type"] == "textpart"

          n = node["n"].to_s.strip
          raise ParseError, "div[@type=\"textpart\"] without @n (censused zero corpus-wide)" if n.empty?

          @current = nil # lines never span textparts
          @path.push(n)
          recurse(node)
          @current = nil
          @path.pop
        end

        def gap(node)
          return if @current.nil?

          emit_marker(CelticLeiden::GAP_MARKER)
          @current[:gaps] << CelticLeiden.gap_annotation(node)
        end

        # A symbol description reads "((…))" and joins the symbols list; a
        # self-closed <g/> contributes nothing (class note).
        def symbol(node)
          description = CelticLeiden.fold(node.text)
          return if description.empty? || @current.nil?

          emit_marker("#{EdbEpidocParser::SYMBOL_OPEN}#{description}#{EdbEpidocParser::SYMBOL_CLOSE}")
          @symbols << description unless @symbols.include?(description)
        end

        def supplied(node)
          @brackets.enter(node)
          counted(node, :@supplied_depth)
          @brackets.leave(@current&.[](:buffer))
        end

        def counted(node, variable)
          instance_variable_set(variable, instance_variable_get(variable) + 1)
          recurse(node)
          instance_variable_set(variable, instance_variable_get(variable) - 1)
        end

        def wrapped(node, open, close)
          cancelling = open == CelticLeiden::CANCELLATION_OPEN
          @del_depth += 1 if cancelling
          emit_marker(open)
          @current[:cancelled] = true if cancelling && @current
          recurse(node)
          emit_marker(close)
          @del_depth -= 1 if cancelling
        end

        def choice(node)
          branch = CelticLeiden.choice_branch(node)
          walk(branch) if branch
        end
      end
      private_constant :Extraction
    end
  end
end
