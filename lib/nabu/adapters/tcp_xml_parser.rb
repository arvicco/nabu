# frozen_string_literal: true

require "nokogiri"
require_relative "tei_page_split"

module Nabu
  module Adapters
    # Streaming parser for one TCP-schema XML document (P82-2) — the
    # eebo2prf.xml.dtd shape shared by the Text Creation Partnership lineage
    # (EEBO-TCP / ECCO-TCP / Evans-TCP) and by the Corpus of Middle English's
    # May-2026 normalization, which is this family's first rider. LOAD-BEARING
    # BY DESIGN: a future EEBO-TCP wave (~60k texts) is meant to ride this
    # exact machinery, so the CME adapter composes the family and owns none
    # of it.
    #
    # The schema is NOT lowercase TEI P5 (the fixture-first verdict, censused
    # on all 297 CME files 2026-08-23): UPPERCASE names under an <ETS> root —
    # <HEADER> (FILEDESC/ENCODINGDESC/PROFILEDESC) then <EEBO> holding the
    # <IDG> identity group and the <TEXT> tree(s). The features that
    # "sometimes surprise even" the TCP's own manager, handled from real
    # bytes:
    #
    #   1. <TEXT> nests inside a <DIV1> of another <TEXT> with NO <GROUP>
    #      (CME00121) — so the citation stack is driven by pure NESTING,
    #      never by the DIV1..DIV7 ladder rank, and TEXT/GROUP/FRONT/BODY/
    #      BACK are transparent structural frames.
    #   2. <IDG ID="CME00000"> is a placeholder SHARED by many files (empty
    #      STC/BIBNO/VID) — captured verbatim as metadata, never an identity;
    #      the caller's urn (in CME: the filename) is the identity.
    #   3. <CHOICE><SIC>/<CORR> order varies and SIC can hold editorial prose
    #      rather than text ("[scratched out in MS.]") — the reading takes
    #      CORR and drops SIC-inside-CHOICE; a standalone <SIC> (no CHOICE)
    #      stays transparent.
    #   4. <GAP DESC="…" DISP="•"/> carries upstream's display glyph — the
    #      reading takes a plain space, like every separator.
    #   5. <AUTHOR/> appears EMPTY before the real <AUTHOR TYPE="add"> — an
    #      empty element never consumes a first-wins header capture.
    #
    # == The citation scheme (positional — the corpus-corporum-tei mold)
    #
    #   <div-path>.<unit-token>     → urn:nabu:cme:tenwives:d2.l7
    #
    # - div-path: each DIV1..DIV7 frame contributes "d<k>" (1-based count of
    #   div-children its PARENT frame has opened; the root frame is the
    #   file), dot-joined. Nesting alone builds the stack (quirk 1).
    # - unit-token: "l<k>" verse <L> / "h<k>" rubric <HEAD> / "p<k>" prose
    #   blocks (P, Q, ITEM, CELL, OPENER, CLOSER, …), ordinals counted per
    #   kind per frame, consumed only by non-empty units. Residual
    #   duplicates disambiguate ":b<n>" (the house belt).
    #
    # == Text discipline (canonical means canonical)
    #
    # <HEAD> is a reading unit here — CME heads are transcribed medieval
    # rubrics, NOT the editorial captions the croala/epidoc families drop.
    # <NOTE>/<TAILNOTE> (marg/foot glosses and end-notes) and <FIGDESC> drop
    # their subtrees from the reading text (a <NOTE> rides the unit's
    # "notes" annotation when the caller arms notes: — P118-R4, EEBO-TCP);
    # <SPEAKER> drops from text but labels its <SP>'s
    # passages via the "speaker" annotation. <PB>, <MILESTONE>, <LB>, <GAP>
    # read as one space (<PB N> additionally tracks the page cite in force —
    # the Migne-column mold). <ADD> and <DEL> both stay transparent (a
    # scribal deletion is transcription, not apparatus). Everything else
    # (<HI>, <SUP>, <SUB>, <ABOVE>, <SEG>, <ABBR>, <SUPPLIED>, <UNCLEAR>,
    # tables/lists…) is transparent reading text. Whitespace collapses,
    # output is NFC.
    #
    # == Header metadata
    #
    # One pass mines the <HEADER>: FILEDESC title/author/editor, the digital
    # PUBLICATIONSTMT (publisher/place/date + IDNO TYPE="dlps" +
    # AVAILABILITY verbatim — the per-file license statement), the BIBLFULL
    # print-source block (source_* keys; absent on direct-from-manuscript
    # transcriptions), LANGUSAGE entries verbatim ("enm=English, Middle
    # (1100-1500)"), the PROFILEDESC/TEXTCLASS/KEYWORDS/TERM subject
    # headings ("subjects" — every heading verbatim, in order; LCSH "--"
    # subdivisions never parsed apart), plus IDG@ID and the first
    # TEXT@LANG. +license_mapper+
    # and +metadata_mapper+ are the corpus-corporum seams: the parser owns
    # capture, the adapter owns judgment.
    #
    # == Streaming
    #
    # Nokogiri::XML::Reader only: the largest CME file is 20 MB (afz9170,
    # the Wycliffite bible) and the house DOM threshold is 5 MB. The corpus
    # carries no named entities beyond the XML built-ins (censused), so the
    # external DTD reference is never fetched (NONET default).
    class TcpXmlParser < StreamingTeiParser
      # const: the printed pages a TCP reading unit may run over before it
      # is cited page by page (TeiPageSplit; the EEBO/ECCO/Evans adapters
      # pass it, CME does not) — every EEBO, ECCO and Evans reading unit of
      # 100,000 characters or more runs over 13 printed pages or more (census
      # of 2026-12-28: 118 units, the fewest 13 dense folio pages). A page
      # count this low alone would re-cite about 5,000 shorter paragraphs
      # (4,702 EEBO, 190 ECCO, 121 Evans), so the rule also asks the length
      # gate (TeiPageSplit::SPLIT_LENGTH): only a unit of 100,000 characters
      # or more is split.
      SPLIT_PAGES = 12

      # One emitted unit: citation suffix, raw accumulated text, annotations.
      Unit = Data.define(:citation, :text, :annotations)
      private_constant :Unit

      # +notes+ (P118-R4 S6): true carries each body <NOTE> (place/n/text)
      # onto its unit's "notes" annotation instead of dropping it whole —
      # EEBO-TCP's notes are the prints' own marginalia; CME's are the
      # modern editor's apparatus (default off). The reading text never
      # changes either way.
      #
      # +page_split+: the printed pages a reading unit may run over before
      # it is cited page by page (TeiPageSplit; nil, the default, never
      # splits). A unit split so is cited <unit>.pg<N> at each <PB N>, or
      # <unit>.im<REF> at a <PB> that prints no page number (REF, the TCP
      # page-image number) — the "page" annotation stays the printed page
      # in force.
      def parse(source, urn:, language:, title: nil, canonical_path: nil,
                license_mapper: nil, metadata_mapper: nil, language_mapper: nil, notes: false,
                page_split: nil)
        path = resolve_canonical_path(source, canonical_path)
        extraction = extract(source, path: path, notes: notes, page_split: page_split)
        units = disambiguate_collisions(extraction.units)
        metadata = (metadata_mapper&.call(extraction.metadata) || {}).merge(extraction.metadata)
        # The P83-1 seam (the license/metadata mold): the adapter judges the
        # document's language claim from the mined header (EEBO-TCP:
        # LANGUSAGE, one entry per file, censused); a declining mapper
        # (nil/false) falls back to the caller's language:.
        language = language_mapper&.call(extraction.metadata) || language
        build_document(units, urn: urn, language: language,
                              title: title || extraction.title,
                              path: path, metadata: metadata,
                              license_override: license_mapper&.call(extraction.metadata["availability"]))
      end

      private

      def extraction_class = Extraction

      def no_passages_message = "no citable passages found under <TEXT>"

      # The single-pass Reader state machine: a header phase mines the
      # <HEADER>, an EEBO phase tracks the nesting-driven div stack and
      # captures unit text.
      class Extraction < StreamingTeiParser::Walker
        DIV_ELEMENTS = %w[DIV1 DIV2 DIV3 DIV4 DIV5 DIV6 DIV7].freeze
        VERSE_UNITS = %w[L].freeze
        HEAD_UNITS = %w[HEAD].freeze
        PROSE_UNITS = %w[P AB Q ITEM CELL LABEL OPENER CLOSER SALUTE SIGNED BYLINE
                         DATELINE TRAILER EPIGRAPH ARGUMENT HEADNOTE STAGE BIBL DATE].freeze
        UNIT_ELEMENTS = (VERSE_UNITS + HEAD_UNITS + PROSE_UNITS).freeze
        SEPARATOR_ELEMENTS = %w[PB MILESTONE LB GAP].freeze
        # FW is forme work — running titles, catchwords, page numbers: the
        # DTD allows it "in a few page-crossing objects (p q letter div
        # etc.) … following directly on pb" (eebo2prf.xml.dtd changelog
        # 2011-05) with #PCDATA content, so inside a page-crossing <P> its
        # running title would leak mid-passage. Apparatus, never reading
        # text (P83-1; censused: 1 FW-bearing file in 5,782 EEBO-P4 files,
        # 0 in all 297 CME files).
        DROPPED_ELEMENTS = %w[NOTE TAILNOTE FIGDESC FW].freeze
        # FRONT/BACK mark passage provenance; BODY is the silent default.
        DIVISION_ELEMENTS = %w[FRONT BACK].freeze
        private_constant :DIV_ELEMENTS, :VERSE_UNITS,
                         :HEAD_UNITS, :PROSE_UNITS, :UNIT_ELEMENTS,
                         :SEPARATOR_ELEMENTS, :DROPPED_ELEMENTS, :DIVISION_ELEMENTS

        Result = Data.define(:units, :title, :metadata)

        def initialize(reader:, path:, notes: false, page_split: nil)
          super(reader: reader, path: path)
          @keep_notes = notes
          @page_split = TeiPageSplit.rule(page_split)
          @page_label = nil # the citation label of the last labelled <PB> (TeiPageSplit)
          @note = nil # the open body <NOTE> capture (P118-R4 S6)
          @pending_notes = [] # notes met between units ride the next unit
          @in_eebo = false
          @seen_text = false
          @drop_depth = nil
          @page = nil
          @divisions = []
          @speakers = []
          @speaker_capture = nil
          @choice_depth = 0
          @frames = [new_frame(nil)]
          @unit = nil
          @units = []
          @header = {}
          @languages = []
          @subjects = []
          @capture = nil
          @contexts = []
        end

        def call
          @reader.each { |node| process(node) }
          raise ParseError, "#{@path}: no <TEXT> element found under <EEBO>" unless @seen_text

          Result.new(units: @units, title: presence(@header[:title]), metadata: metadata)
        end

        private

        def new_frame(component)
          { component: component, child_divs: 0, l: 0, p: 0, h: 0 }
        end

        # -- dispatch ---------------------------------------------------------

        def start_element(node)
          name = node.name
          return enter_eebo(node, name) unless @in_eebo
          return if dropping?

          if DROPPED_ELEMENTS.include?(name)
            return if node.empty_element?

            @drop_depth = node.depth
            open_note(node) if name == "NOTE" && @keep_notes
            return
          end

          case name
          when "TEXT" then start_text(node)
          when "IDG" then @header[:idg_id] ||= presence(node.attribute("ID"))
          when "SPEAKER" then start_speaker(node)
          when "CHOICE" then @choice_depth += 1 unless node.empty_element?
          when "SIC" then start_sic(node)
          when *DIV_ELEMENTS then open_div(node)
          when *UNIT_ELEMENTS then open_unit(node, name)
          when *SEPARATOR_ELEMENTS then separator(node, name)
          when *DIVISION_ELEMENTS then @divisions.push(name) unless node.empty_element?
          when "SP" then @speakers.push(nil) unless node.empty_element?
          end
        end

        def end_element(node)
          name = node.name
          return header_end(name) unless @in_eebo

          if dropping?
            if node.depth == @drop_depth
              @drop_depth = nil
              close_note
            end
            return
          end

          case name
          when "SPEAKER" then @speaker_capture = nil
          when "CHOICE" then @choice_depth -= 1 if @choice_depth.positive?
          when *DIV_ELEMENTS then close_div
          when *UNIT_ELEMENTS then close_unit(node, name)
          when *DIVISION_ELEMENTS then @divisions.pop if @divisions.last == name
          when "SP" then @speakers.pop unless @speakers.empty?
          end
        end

        def text_node(node)
          value = node.value.to_s
          if !@in_eebo
            @capture << value if @capture
          elsif dropping?
            @note["text"] << value if @note
          elsif @speaker_capture
            @speaker_capture << value
          elsif @unit
            @unit[:text] << value
          end
        end

        # -- the EEBO phase entry / structural frames -------------------------

        def enter_eebo(node, name)
          if name == "EEBO"
            @in_eebo = true
            @capture = nil
          else
            header_start(node, name)
          end
        end

        def start_text(node)
          @seen_text = true
          @header[:text_lang] ||= presence(node.attribute("LANG"))
        end

        # SPEAKER labels its <SP>'s passages; its text never reads. Inside an
        # open unit (defensive — unseen upstream) it drops like apparatus.
        def start_speaker(node)
          return if node.empty_element?

          if @unit || @speakers.empty?
            @drop_depth = node.depth
          else
            @speaker_capture = (@speakers[-1] = +"")
          end
        end

        # SIC inside CHOICE is the typo record — dropped; the reading takes
        # CORR (quirk 3). A standalone SIC stays transparent.
        def start_sic(node)
          return unless @choice_depth.positive?

          @drop_depth = node.depth unless node.empty_element?
        end

        def open_div(node)
          parent = @frames.last
          parent[:child_divs] += 1
          frame = new_frame("d#{parent[:child_divs]}")
          frame[:type] = presence(node.attribute("TYPE"))
          frame[:n] = presence(node.attribute("N"))
          @frames << frame unless node.empty_element?
        end

        def close_div
          @frames.pop if @frames.size > 1
        end

        def div_path
          @frames.filter_map { |frame| frame[:component] }.join(".")
        end

        # -- reading units ----------------------------------------------------

        def open_unit(node, name)
          return if @unit || node.empty_element? # nested unit-openers stay transparent

          @unit = { tag: name, depth: node.depth, n: presence(node.attribute("N")),
                    text: +"", page: @page, speaker: presence(@speakers.last),
                    division: @divisions.last, notes: @pending_notes, pages: [[@page_label, 0, 0, @page]] }
          @pending_notes = []
        end

        # -- body notes (P118-R4 S6, armed by notes: true) -------------------

        def open_note(node)
          @note = { "place" => presence(node.attribute("PLACE")), "n" => presence(node.attribute("N")),
                    "text" => +"" }
        end

        # A note inside an open unit rides that unit; one met between units
        # rides the next unit opened (a marginal gloss beside a paragraph
        # start). Blank notes mint nothing.
        def close_note
          note = @note
          @note = nil
          return if note.nil?

          text = Normalize.nfc(note["text"].gsub(/[[:space:]]+/, " ").strip)
          return if text.empty?

          entry = note.merge("text" => text).compact
          @unit ? @unit[:notes] << entry : @pending_notes << entry
        end

        def close_unit(node, name)
          return unless @unit && @unit[:tag] == name && @unit[:depth] == node.depth

          unit = @unit
          @unit = nil
          # Empty unit consumes no ordinal. Unicode-blank, NOT String#strip:
          # the corpus carries <P>&#xA0;</P> placeholders (CME00006 and kin,
          # censused) — an NBSP survives strip but collapses to nothing, and
          # the two notions disagreeing minted an empty Passage.
          return if blank?(unit[:text])

          frame = @frames.last
          token = unit_token(unit[:tag], frame)
          path = div_path
          citation = path.empty? ? token : "#{path}.#{token}"
          return if emitted_by_page?(unit, frame, citation)

          @units << Unit.new(citation: citation, text: unit[:text],
                             annotations: annotations_for(unit, frame))
        end

        # A unit over more than @page_split printed pages that hold text,
        # one unit per page (TeiPageSplit): each page's text, the notes met
        # on it, the printed page in force on it. False when it stays whole.
        def emitted_by_page?(unit, frame, citation)
          return false unless @page_split && unit[:pages].size > @page_split.pages

          pages = unit[:pages]
          kept = pages.each_with_index.filter_map do |(label, start, notes, page), index|
            following = pages[index + 1]
            text = unit[:text][start...(following ? following[1] : unit[:text].length)]
            [label, text, notes, page] unless blank?(text)
          end
          return false unless @page_split.split?(kept.size, unit[:text])

          citations = TeiPageSplit.citations(citation, kept.map(&:first), mark: "")
          kept.each_with_index do |(_label, text, notes, page), at|
            first = at.zero? ? 0 : notes
            last = kept[at + 1] ? kept[at + 1][2] : unit[:notes].size
            part = unit.merge(page: at.zero? ? unit[:page] : page, notes: unit[:notes][first...last])
            @units << Unit.new(citation: citations[at], text: text, annotations: annotations_for(part, frame))
          end
          true
        end

        def unit_token(tag, frame)
          case tag
          when *VERSE_UNITS then "l#{frame[:l] += 1}"
          when *HEAD_UNITS then "h#{frame[:h] += 1}"
          else "p#{frame[:p] += 1}"
          end
        end

        def annotations_for(unit, frame)
          {
            "addressing" => "structural-ordinal",
            "unit" => unit[:tag].downcase,
            "div_type" => frame[:type],
            "div_n" => frame[:n],
            "n" => unit[:n],
            "page" => unit[:page],
            "speaker" => flatten(unit[:speaker]),
            "division" => unit[:division]&.downcase,
            "notes" => (unit[:notes].empty? ? nil : unit[:notes])
          }.compact
        end

        # A separator reads as a space; <PB N> additionally tracks the page
        # cite in force — a unit whose text starts ON its first inner <PB>
        # is cited at that page (the corpus-corporum column mold).
        def separator(node, name)
          if name == "PB" && (page = presence(node.attribute("N")))
            @unit[:page] = page if @unit && blank?(@unit[:text])
            @page = page
          end
          page_break(node) if name == "PB" && @page_split
          @unit[:text] << " " if @unit
        end

        # A <PB> as a page boundary of the open unit (TeiPageSplit): labelled
        # by its printed number, else by its page-image number; a PB with
        # neither is no boundary.
        def page_break(node)
          label = if (page = presence(node.attribute("N")))
                    "pg#{page}"
                  elsif (image = presence(node.attribute("REF")))
                    "im#{image}"
                  end
          return unless label

          @page_label = label
          @unit[:pages] << [label, @unit[:text].length, @unit[:notes].size, @page] if @unit
        end

        # -- the HEADER phase (first-wins captures, context-flagged) ----------
        #
        # Self-closing elements never open a capture (the openmgh P56
        # lesson — and quirk 5's empty <AUTHOR/> depends on it).

        CONTEXT_ELEMENTS = %w[FILEDESC TITLESTMT PUBLICATIONSTMT SOURCEDESC
                              BIBLFULL LANGUSAGE AVAILABILITY KEYWORDS].freeze
        private_constant :CONTEXT_ELEMENTS

        def header_start(node, name)
          if CONTEXT_ELEMENTS.include?(name) && !node.empty_element?
            @contexts.push(name)
            open_capture(:availability) if name == "AVAILABILITY"
            return
          end
          header_field(node, name)
        end

        def header_field(node, name)
          return if node.empty_element?

          case name
          when "TITLE" then open_capture(source_scoped(:title)) if context?("TITLESTMT")
          when "AUTHOR" then open_capture(source_scoped(:author))
          when "EDITOR" then open_capture(source_scoped(:editor))
          when "PUBLISHER" then open_capture(source_scoped(:publisher)) if context?("PUBLICATIONSTMT")
          when "PUBPLACE" then open_capture(source_scoped(:pub_place)) if context?("PUBLICATIONSTMT")
          when "DATE" then open_capture(source_scoped(:pub_date)) if context?("PUBLICATIONSTMT")
          when "IDNO" then open_capture(:idno) if idno_capture?(node)
          when "LANGUAGE" then start_language(node)
          when "TERM" then start_term
          end
        end

        # The BIBLFULL (print source) block mints source_* keys; pub_date
        # stays "date" on the source side (the print edition's own year).
        SOURCE_KEYS = { title: :source_title, author: :source_author, editor: :source_editor,
                        publisher: :source_publisher, pub_place: :source_pub_place,
                        pub_date: :source_date }.freeze
        private_constant :SOURCE_KEYS

        def source_scoped(key)
          context?("BIBLFULL") ? SOURCE_KEYS.fetch(key) : key
        end

        # TYPE case-insensitive: CME writes "dlps", the EEBO-TCP generation
        # "DLPS" (censused ×3,325) — same schema, case drift between
        # generations.
        def idno_capture?(node)
          context?("PUBLICATIONSTMT") && !context?("BIBLFULL") &&
            node.attribute("TYPE")&.casecmp?("dlps")
        end

        def start_language(node)
          return unless context?("LANGUSAGE")

          @languages << { id: presence(node.attribute("ID")), label: +"" }
          @capture = @languages.last[:label]
        end

        # TEXTCLASS/KEYWORDS/TERM — the catalog's subject headings, every
        # TERM kept (not first-wins). An EEBO Phase II TERM may carry a
        # MARC heading TYPE ("genre/form", "geographic name", …; 7,341
        # phase-2 files, censused 2026-10-19): deliberately not mined —
        # the heading text is the claim, and the type restates what its
        # own wording already says.
        def start_term
          return unless context?("KEYWORDS")

          @subjects << +""
          @capture = @subjects.last
        end

        # Only a capture-opening element's end closes the capture — inner
        # markup (<HI>) stays transparent inside a captured field.
        CAPTURE_CLOSERS = %w[TITLE AUTHOR EDITOR PUBLISHER PUBPLACE DATE IDNO
                             LANGUAGE AVAILABILITY TERM].freeze
        private_constant :CAPTURE_CLOSERS

        def header_end(name)
          @capture = nil if CAPTURE_CLOSERS.include?(name)
          @contexts.pop if CONTEXT_ELEMENTS.include?(name) && @contexts.last == name
        end

        def context?(name) = @contexts.include?(name)

        # First value wins per field; an already-filled buffer never reopens.
        def open_capture(key)
          return if @header.key?(key)

          @capture = (@header[key] = +"")
        end

        def metadata
          {
            "title" => flatten(@header[:title]),
            "author" => flatten(@header[:author]),
            "editor" => flatten(@header[:editor]),
            "publisher" => flatten(@header[:publisher]),
            "pub_place" => flatten(@header[:pub_place]),
            "pub_date" => flatten(@header[:pub_date]),
            "idno" => flatten(@header[:idno]),
            "availability" => flatten(@header[:availability]),
            "source_title" => flatten(@header[:source_title]),
            "source_author" => flatten(@header[:source_author]),
            "source_editor" => flatten(@header[:source_editor]),
            "source_publisher" => flatten(@header[:source_publisher]),
            "source_pub_place" => flatten(@header[:source_pub_place]),
            "source_date" => flatten(@header[:source_date]),
            "language_usage" => language_usage,
            "subjects" => subjects,
            "idg_id" => @header[:idg_id],
            "text_lang" => @header[:text_lang]
          }.compact
        end

        # The headings verbatim (whitespace-collapsed) in file order, a
        # repeated heading once; nil when the file carries none.
        def subjects
          headings = @subjects.filter_map { |heading| flatten(heading) }.uniq
          headings.empty? ? nil : headings
        end

        def language_usage
          entries = @languages.filter_map do |entry|
            label = flatten(entry[:label])
            next unless label || entry[:id]

            entry[:id] ? "#{entry[:id]}=#{label}" : label
          end
          entries.empty? ? nil : entries.join("; ")
        end

        # -- helpers ----------------------------------------------------------

        # Unicode-blank — the same [[:space:]] notion the collapse uses, so
        # the emit gate and the collapse can never disagree again.
        # Blank = no BASE characters: whitespace and bare combining marks
        # only. NBSP placeholders (<P>&#xA0;</P>, CME00006 and kin) survive
        # String#strip; orphaned combining marks (A15970's 20 U+0304-only
        # <P>s — suspension macrons whose base letters are GAP'd) survive
        # the whitespace test but empty under the search fold, and an
        # empty text_normalized fails Passage validation. Neither is
        # citable text; both consume no ordinal.
        def blank?(text)
          text.match?(/\A[[:space:]\p{M}]*\z/)
        end
      end
      private_constant :Extraction
    end
  end
end
