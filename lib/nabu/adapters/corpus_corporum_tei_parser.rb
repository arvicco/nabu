# frozen_string_literal: true

require "nokogiri"
require_relative "tei_page_split"

module Nabu
  module Adapters
    # Streaming parser for one Corpus Córporum (mlat.uzh.ch) TEI P5 document —
    # a bespoke parser family (P80-2), SIBLING to CroalaTeiParser, not a reuse.
    # The compose-an-existing-family bet was REFUTED from the real bytes:
    #
    #   1. Patrologia Latina files wrap the ENTIRE reading text — Migne's
    #      monitum AND the work itself — in <body><note><div1> (censused on
    #      every sampled PL opusculum). The blanket drop-<note> rule shared by
    #      epidoc/croala-tei/openmgh-tei parses every such document to ZERO
    #      passages. Here a <note> is TRANSPARENT when it plays structure
    #      (opened outside any reading unit) and APPARATUS (dropped) when it
    #      interrupts one — the letter's seven inline source citations drop,
    #      the letter itself survives.
    #   2. Divisions are the numbered div1/div2 ladder (plus bare div in other
    #      corpora); croala-tei walks only <div>.
    #   3. <pb n="0637A"/> milestones are Migne COLUMN cites — the standard way
    #      PL is referenced — worth carrying as provenance, not just a space.
    #
    # Upstream warns "some of them do not validate as TEI" — this family is
    # tolerant of structure (positional addressing assumes nothing beyond
    # well-formedness) and malformed XML raises ParseError → quarantine,
    # never a crashed sync.
    #
    # == The citation scheme (positional — the croala-tei mold)
    #
    #   <div-path>.<unit-token>
    #
    # - div-path: each ancestor div/div1..div9 contributes "d<k>" (1-based
    #   sibling position; @xml:id verbatim when one exists), dot-joined.
    #   The structural-note wrapper is invisible to the path.
    # - unit-token: "l<k>" verse / "p<k>" prose (<p>/<opener>/<closer>),
    #   ordinals counted per div per kind, consumed only by non-empty units.
    #   Residual duplicates disambiguate ":b<n>" (the house belt).
    #
    # → urn:nabu:corpus-corporum:10468:d1.p2
    #
    # Annotations: addressing "structural-ordinal", the unit kind, the
    # enclosing div's @type/@n where present, the unit's own @n, and "column" —
    # the Migne column in force where the unit's text begins (its first inner
    # <pb n> when the unit opens on one, else the last column seen).
    #
    # == Text discipline (canonical means canonical)
    #
    # Capture only inside <text><body>, per reading unit. <head> and inline
    # <note> drop their subtrees; <lb>, <pb>, <milestone>, <gap> leave a
    # space; everything else is transparent reading text (<hi>, <supplied>,
    # <persName> … keep their characters — OCR quirks reproduced, never
    # "cleaned"). Whitespace collapses, output is NFC (lat is not exempt).
    #
    # == Lists, tables and cross-reference stubs (the 2026-11-13 review)
    #
    # A text whose body is ONLY lists or tables — a papal catalogue, a
    # glossary, a calendar, a table of notae — has no l/p unit at all. Each
    # <item> is then a block "i<k>" and each table <row> a block "r<k>" (its
    # cells space-joined; a list nested in a cell stays part of the row),
    # counted per div like the l/p ordinals. The blocks are collected beside
    # the ordinary units and used ONLY when those come out empty, so a list
    # beside reading paragraphs (contents, sigla) stays out and no loaded
    # document gains or moves a passage. A <note> inside a block is
    # apparatus (excluded from the block text, the inline-note rule).
    #
    # PL also prints a placeholder where a work stands elsewhere in the
    # series: a <head> and a <p> holding only a short parenthesized
    # editorial pointer — "(Vide infra inter Opera sancti Desiderii, …
    # col. 261.)", "(Exstat inter epistolas S. Bernardi …)". Such a text has
    # no reading text of its own and is SKIPPED BY RULE (DocumentSkipped),
    # never quarantined. The rule keys on the POINTER shape — every unit
    # empty but for its notes, every such note parenthesized and at most
    # STUB_NOTE_LIMIT characters, no other body text — never on note-
    # wrapping alone: this corpus wraps whole real texts in <note>, and
    # those parse through the structural-note rule above.
    #
    # == Header metadata (the 80-1 provenance/license capture)
    #
    # The same pass mines the teiHeader: titleStmt title + author (name,
    # nested floruit <date>, @ref — VIAF), editionStmt edition/editor,
    # publicationStmt publisher/pubPlace/date, seriesStmt title/idno (the PL
    # volume + the corpus's own work id), langUsage @ident, and — when a
    # header ever carries one — <availability>/<licence> verbatim (text +
    # @target). The sampled PL headers are license-SILENT; the caller maps
    # availability to a license_override (nil when silent — the source class
    # governs).
    #
    # == Streaming
    #
    # Nokogiri::XML::Reader only: PL single texts reach several MB (largest
    # authors carry 100k+ word works) and the house DOM threshold is 5 MB.
    class CorpusCorporumTeiParser < StreamingTeiParser
      VERSE_UNITS = %w[l].freeze
      PROSE_UNITS = %w[p opener closer].freeze
      UNIT_ELEMENTS = (VERSE_UNITS + PROSE_UNITS).freeze
      private_constant :VERSE_UNITS, :PROSE_UNITS, :UNIT_ELEMENTS

      # One emitted unit: citation suffix, raw accumulated text, annotations.
      Unit = Data.define(:citation, :text, :annotations)
      private_constant :Unit

      # const: the Migne columns a reading unit may run over before it is
      # cited column by column (TeiPageSplit) — every unit of 100,000
      # characters or more runs over 161 columns or more (census of
      # 2026-12-28: four units, in PL 13 and PL 111); 41 units of 902,801
      # run over 60.
      SPLIT_COLUMNS = 100

      # The longest editorial pointer the stub rule accepts (the 2026-11-13
      # census: 12 PL stubs, notes of 24-464 characters).
      STUB_NOTE_LIMIT = 500

      # The discovery-accounting note of a skipped cross-reference stub.
      STUB_REASON = "cross-reference stub — the body holds only an editorial pointer to text printed elsewhere"

      # +license_mapper+: an optional callable mapping the header's verbatim
      # availability text (or nil) to a license_override class or nil — the
      # adapter owns the mapping policy, the parser owns the capture.
      # +metadata_mapper+ (P81-1): an optional callable given the extracted
      # header metadata, returning extra keys to merge (the adapter's
      # dating envelope) — the parser owns the capture, the adapter the
      # judgment; header keys always win a collision.
      #
      # +page_split+: the Migne columns a reading unit may run over before
      # it is cited column by column (TeiPageSplit — <unit>.c<column> at
      # each <pb n>, the piece's column its "column" annotation); nil, the
      # default, never splits.
      def parse(source, urn:, language:, title: nil, canonical_path: nil,
                license_mapper: nil, metadata_mapper: nil, page_split: nil)
        path = resolve_canonical_path(source, canonical_path)
        extraction = extract(source, path: path, page_split: page_split)
        raise DocumentSkipped.new("#{path}: #{STUB_REASON}", reason: STUB_REASON) if extraction.stub

        units = disambiguate_collisions(extraction.units)
        metadata = (metadata_mapper&.call(extraction.metadata) || {}).merge(extraction.metadata)
        build_document(units, urn: urn, language: language,
                              title: title || extraction.title,
                              path: path, metadata: metadata,
                              license_override: license_mapper&.call(extraction.metadata["availability"]))
      end

      private

      def extraction_class = Extraction

      # The single-pass Reader state machine: a header phase mines provenance,
      # a body phase tracks the div stack and captures unit text.
      class Extraction < StreamingTeiParser::Walker
        DIV_ELEMENTS = %w[div div1 div2 div3 div4 div5 div6 div7 div8 div9].freeze
        SEPARATOR_ELEMENTS = %w[lb pb milestone gap].freeze
        # <head> always drops; <note> drops ONLY inside an open unit (the
        # structural-wrapper rule — the class note).
        DROPPED_ELEMENTS = %w[head].freeze
        private_constant :DIV_ELEMENTS,
                         :SEPARATOR_ELEMENTS, :DROPPED_ELEMENTS

        Result = Data.define(:units, :title, :metadata, :stub)
        BLOCK_ELEMENTS = { "item" => "i", "row" => "r" }.freeze
        private_constant :BLOCK_ELEMENTS

        def initialize(reader:, path:, page_split: nil)
          super(reader: reader, path: path)
          @page_split = TeiPageSplit.rule(page_split)
          @seen_body = false
          @in_body = false
          @drop_depth = nil
          @column = nil
          @div_frames = [{ component: nil, child_divs: 0, verse: 0, prose: 0, type: nil, n: nil }]
          @unit = nil
          @units = []
          @block = nil        # open list item / table row (the fallback grain)
          @block_note = nil   # depth of a <note> excluded from the open block
          @blocks = []
          @note_capture = nil # text of an inline note dropped from a unit
          @stub_notes = []    # notes of units that held nothing else
          @stray_text = false # body text outside every unit and block
          @header = {}
          @capture = nil
          @contexts = []
        end

        def call
          @reader.each { |node| process(node) }
          raise ParseError, "#{@path}: no <text><body> found" unless @seen_body

          units = @units.empty? ? @blocks : @units
          Result.new(units: units, title: presence(@header[:title]), metadata: metadata,
                     stub: units.empty? && stub?)
        end

        private

        # -- dispatch ---------------------------------------------------------

        def start_element(node)
          name = local_name(node)
          return enter_body(node) if name == "body" && !@in_body
          return header_start(node, name) unless @seen_body
          return unless @in_body
          return if dropping?

          if DROPPED_ELEMENTS.include?(name) || (name == "note" && @unit)
            drop(node, note: name == "note")
            return
          end

          case name
          when *DIV_ELEMENTS then open_div(node)
          when *UNIT_ELEMENTS then open_unit(node, name)
          when *SEPARATOR_ELEMENTS then separator(node, name)
          when *BLOCK_ELEMENTS.keys then open_block(node, name)
          when "cell" then @block[:text] << " " if @block
          when "note" then @block_note ||= node.depth if @block && !node.empty_element?
          end
        end

        def drop(node, note:)
          return if node.empty_element?

          @drop_depth = node.depth
          @note_capture = +"" if note
        end

        def end_element(node)
          name = local_name(node)
          return header_end(name) unless @seen_body
          return unless @in_body

          if dropping?
            end_drop if node.depth == @drop_depth
            return
          end

          case name
          when "body" then @in_body = false
          when *DIV_ELEMENTS then close_div
          when *UNIT_ELEMENTS then close_unit(node, name)
          when *BLOCK_ELEMENTS.keys then close_block(node, name)
          when "note" then @block_note = nil if @block_note == node.depth
          end
        end

        def end_drop
          @drop_depth = nil
          @unit[:notes] << flatten(@note_capture) if @note_capture && @unit && flatten(@note_capture)
          @note_capture = nil
        end

        def text_node(node)
          value = node.value.to_s
          if !@seen_body
            @capture << value if @capture
          elsif !@in_body
            nil
          elsif dropping?
            @note_capture << value if @note_capture
          elsif @unit
            @unit[:text] << value
          elsif @block
            @block[:text] << value unless @block_note
          elsif !value.strip.empty?
            @stray_text = true
          end
        end

        # -- header (the 80-1 provenance capture) -----------------------------
        #
        # Context-flagged single-pass capture: the enclosing *Stmt decides
        # what a <title>/<date>/<idno> means. Self-closing elements never
        # open a capture (the openmgh P56 lesson — no end event would close
        # it and the buffer would drain the rest of the header).

        CONTEXT_ELEMENTS = %w[titleStmt editionStmt publicationStmt seriesStmt
                              author availability langUsage].freeze
        private_constant :CONTEXT_ELEMENTS

        def header_start(node, name)
          if CONTEXT_ELEMENTS.include?(name) && !node.empty_element?
            @contexts.push(name)
            @header[:author_ref] ||= presence(node.attribute("ref")) if name == "author"
            open_capture(:author) if name == "author"
            open_capture(:availability) if name == "availability"
            return
          end
          header_field(node, name)
        end

        def header_field(node, name)
          case name
          when "title" then open_capture(title_key) unless node.empty_element?
          when "date" then open_capture(date_key) if date_key && !node.empty_element?
          when "idno" then open_capture(:series_idno) if context?("seriesStmt") && !node.empty_element?
          when "edition" then open_capture(:edition) if context?("editionStmt") && !node.empty_element?
          when "editor" then open_capture(:editor) if context?("editionStmt") && !node.empty_element?
          when "publisher" then open_capture(:publisher) if context?("publicationStmt") && !node.empty_element?
          when "pubPlace" then open_capture(:pub_place) if context?("publicationStmt") && !node.empty_element?
          when "language" then @header[:language_ident] ||= presence(node.attribute("ident")) if context?("langUsage")
          when "licence"
            @header[:license_url] ||= presence(node.attribute("target"))
            open_capture(:availability) unless node.empty_element?
          end
        end

        # Only a capture-opening element's end closes the capture — inner
        # markup (<hi>, <emph>) stays transparent inside a captured field.
        CAPTURE_CLOSERS = %w[title date idno edition editor publisher pubPlace
                             author availability licence].freeze
        private_constant :CAPTURE_CLOSERS

        def header_end(name)
          @capture = nil if CAPTURE_CLOSERS.include?(name)
          @contexts.pop if CONTEXT_ELEMENTS.include?(name) && @contexts.last == name
        end

        def title_key
          context?("seriesStmt") ? :series : :title
        end

        def date_key
          return :author_date if context?("author")
          return :pub_date if context?("publicationStmt")

          nil
        end

        def context?(name) = @contexts.include?(name)

        # First value wins per field; an already-filled buffer never reopens.
        def open_capture(key)
          return if @header.key?(key)

          @capture = (@header[key] = +"")
        end

        def metadata
          {
            "author" => flatten(@header[:author]),
            "author_date" => flatten(@header[:author_date]),
            "author_ref" => @header[:author_ref],
            "edition" => flatten(@header[:edition]),
            "editor" => flatten(@header[:editor]),
            "publisher" => flatten(@header[:publisher]),
            "pub_place" => flatten(@header[:pub_place]),
            "pub_date" => flatten(@header[:pub_date]),
            "series" => flatten(@header[:series]),
            "series_idno" => flatten(@header[:series_idno]),
            "language_ident" => @header[:language_ident],
            "availability" => flatten(@header[:availability]),
            "license_url" => @header[:license_url]
          }.compact
        end

        # -- body: div context ------------------------------------------------

        def enter_body(node)
          @seen_body = true
          @capture = nil
          @in_body = !node.empty_element?
        end

        def open_div(node)
          parent = @div_frames.last
          parent[:child_divs] += 1
          component = presence(node.attribute("xml:id")) || "d#{parent[:child_divs]}"
          frame = { component: component, child_divs: 0, verse: 0, prose: 0,
                    type: presence(node.attribute("type")), n: presence(node.attribute("n")) }
          @div_frames << frame unless node.empty_element?
        end

        def close_div
          @div_frames.pop if @div_frames.size > 1
        end

        def div_path
          @div_frames.filter_map { |frame| frame[:component] }.join(".")
        end

        # -- body: reading units ----------------------------------------------

        def open_unit(node, name)
          return if @unit || node.empty_element? # nested unit-openers stay transparent

          @unit = { tag: name, depth: node.depth, n: presence(node.attribute("n")),
                    text: +"", column: @column, notes: [], columns: [[@column, 0]] }
        end

        def close_unit(node, name)
          return unless @unit && @unit[:tag] == name && @unit[:depth] == node.depth

          unit = @unit
          @unit = nil
          if unit[:text].strip.empty? # empty unit consumes no ordinal
            @stub_notes.concat(unit[:notes])
            return
          end

          frame = @div_frames.last
          token = VERSE_UNITS.include?(unit[:tag]) ? "l#{frame[:verse] += 1}" : "p#{frame[:prose] += 1}"
          path = div_path
          citation = path.empty? ? token : "#{path}.#{token}"
          return if emitted_by_column?(unit, frame, citation)

          @units << Unit.new(citation: citation, text: unit[:text],
                             annotations: annotations_for(unit, frame))
        end

        # A unit over more than @page_split Migne columns that hold text, one
        # unit per column (TeiPageSplit); false when it stays whole.
        def emitted_by_column?(unit, frame, citation)
          return false unless @page_split && unit[:columns].size > @page_split.pages

          columns = unit[:columns]
          kept = columns.each_with_index.filter_map do |(column, start), index|
            following = columns[index + 1]
            text = unit[:text][start...(following ? following[1] : unit[:text].length)]
            [column, text] unless text.strip.empty?
          end
          return false unless @page_split.split?(kept.size, unit[:text])

          citations = TeiPageSplit.citations(citation, kept.map(&:first), mark: "c")
          kept.each_with_index do |(column, text), at|
            part = unit.merge(column: at.zero? ? unit[:column] : column)
            @units << Unit.new(citation: citations[at], text: text, annotations: annotations_for(part, frame))
          end
          true
        end

        # -- body: list items / table rows (the empty-document fallback) -------

        def open_block(node, name)
          return if @unit || @block || node.empty_element? # nested blocks stay transparent

          @block = { tag: name, depth: node.depth, n: presence(node.attribute("n")),
                     text: +"", column: @column }
        end

        def close_block(node, name)
          return unless @block && @block[:tag] == name && @block[:depth] == node.depth

          block = @block
          @block = nil
          @block_note = nil
          return if block[:text].strip.empty?

          frame = @div_frames.last
          key = :"block_#{name}"
          token = "#{BLOCK_ELEMENTS.fetch(name)}#{frame[key] = frame.fetch(key, 0) + 1}"
          path = div_path
          @blocks << Unit.new(citation: path.empty? ? token : "#{path}.#{token}", text: block[:text],
                              annotations: annotations_for(block, frame))
        end

        # The cross-reference stub shape (see the class note): nothing but
        # short parenthesized pointers in otherwise-empty units.
        def stub?
          return false if @stray_text || @stub_notes.empty?

          @stub_notes.all? do |note|
            note.start_with?("(") && note.end_with?(")") && note.length <= STUB_NOTE_LIMIT
          end
        end

        def annotations_for(unit, frame)
          {
            "addressing" => "structural-ordinal",
            "unit" => unit[:tag],
            "div_type" => frame[:type],
            "div_n" => frame[:n],
            "n" => unit[:n],
            "column" => unit[:column]
          }.compact
        end

        # A separator leaves a space in the open unit; <pb n> additionally
        # tracks the Migne column — a unit whose text starts ON its first
        # inner pb is cited at that column (the letter opening "<p><pb
        # n='0637A'/>Fraternae…"), otherwise at the column it opened in.
        def separator(node, name)
          if name == "pb" && (column = presence(node.attribute("n")))
            open = @unit || @block
            open[:column] = column if open && open[:text].strip.empty?
            @column = column
            @unit[:columns] << [column, @unit[:text].length] if @unit && @page_split
          end
          (@unit || @block)&.[](:text)&.<<(" ")
        end

        # -- helpers ----------------------------------------------------------
      end
      private_constant :Extraction
    end
  end
end
