# frozen_string_literal: true

require "nokogiri"
require_relative "celtic_leiden"
require_relative "tei_page_split"

module Nabu
  module Adapters
    # Streaming parser for one TEI EpiDoc / CapiTainS edition file — the first
    # parser family (architecture §3): a standalone, individually tested
    # component that adapters (Perseus, First1KGreek, Papyri.info) compose.
    #
    # The parser is streaming by contract: Perseus has >5 MB editions, so the
    # only Nokogiri entry point here is Nokogiri::XML::Reader — a
    # whole-document DOM is never built (CLAUDE.md "things that look like good
    # ideas but aren't"; enforced structurally by the test suite).
    #
    # == How a file is read
    #
    # One pass over the document. The teiHeader streams past first: every
    # <cRefPattern> of the CTS refsDecl is recorded; the pattern with the MOST
    # regex capture groups is the lowest/deepest citation level, its @n is the
    # unit to collect (e.g. "line", "verse"), and the last tei:* step of its
    # replacementPattern xpath names the leaf element (tei:l vs tei:div).
    # Citation levels come from the refsDecl ONLY — div nesting is not
    # trusted (see quirks). In the body, passages are the leaf citation units
    # inside div[@type="edition"]; the citation path is the @n values of
    # ancestor divs that ARE citation levels plus the leaf's own @n, joined
    # with "." (2 John: chapter@n + "." + verse@n; Hymns/Ausonius: l/@n alone).
    # A div counts as a citation level only when its @subtype matches a
    # cRefPattern unit name — that is the CapiTainS convention, and it is what
    # keeps structural divs out of the citation path.
    #
    # == Structural retry (P6-1) — when the subtype convention fails
    #
    # A large quarantine class (the Iliad among it) declares a sound citation
    # scheme whose cRefPattern unit names do NOT match the body's div
    # subtypes: case shifts (unit "book" vs subtype "Book" — the Iliad),
    # renamed labels (unit "book" vs subtype "chapter" — Nicomachus), unit
    # names absent from the header (<cRefPattern> with no @n at all —
    # Diodorus grc6). For all of them the deepest cRefPattern's
    # replacementPattern xpath still states the real citation structure
    # explicitly: which elements carry the citation components ($1..$D) and
    # which are structural (bare steps, e.g. Ausonius' section div appears as
    # a bare tei:div step). So when — and ONLY when — the subtype pass raises
    # a citation-shape ParseError (depth mismatch, missing @n, no citable
    # passages, duplicate urn), the file is re-read matching the body against
    # that xpath with strict axis semantics: a child-axis step must match a
    # direct child of the previous match, a descendant-axis step may match at
    # any depth below it, and an element that fails a required predicate (a
    # $-bound step missing @n) is not selected — exactly what a CTS resolver
    # evaluating the declared xpath would do. Files whose declaration
    # genuinely contradicts the body fail both passes and stay quarantined,
    # with a message naming both failures.
    #
    # A step may name its element by a NAME UNION — "*[self::tei:p or
    # self::tei:l]" (Perseus' 2026-08 citeStructure refresh of the Ausonius
    # files: a prose preface paragraph and verse lines cited alike under one
    # poem div). It selects any of the named elements, exactly as the xpath
    # engine would; no other wildcard form is accepted.
    #
    # FROZEN-URN SAFETY: the retry runs strictly after the subtype pass has
    # raised. Every document that parsed cleanly before P6-1 succeeds in the
    # unchanged first pass and never reaches the retry, so its urns and
    # passage text are byte-identical by construction; documents that were
    # quarantined never entered the catalog, so their urns are free to
    # define. (Verified empirically against the live catalog before commit:
    # read-only re-parse of all loaded perseus/first1k documents → identical
    # urns + text; see the P6-1 worklog entry.)
    #
    # == Text extraction rules
    #
    # - Mixed content is concatenated; <note> subtrees are dropped from the
    #   text (editorial, not the work) — their text rides the "notes"
    #   annotation instead (see "Inline layers" below). <app>/<rdg>: see
    #   "apparatus" below; <gap>/<del>/<supplied> read through.
    # - <choice> puts ONE reading in the text — the house preference shared
    #   with the Leiden families (CelticLeiden::CHOICE_PREFERENCE): corr >
    #   reg > lem > expan > the first child — so a transcription that keeps
    #   the print's misprint as <sic> beside the editor's <corr> reads the
    #   correction (Livy 21.1.1: "Carthaginienses", never "Uarthagmienses
    #   Carthaginienses"), whichever order upstream wrote the pair. Every
    #   reading is kept: the passage's "choices" annotation records each
    #   choice with two or more readings as { "shown" => name, <child name>
    #   => text, … } in document order. Whitespace BETWEEN the children is
    #   layout, never text. A child the caller names as apparatus (below)
    #   is no reading at all — Formulae's muted <expan> leaves its printed
    #   <abbr> as the one reading, and a lone reading mints no annotation.
    #   An <abbr> wrapped INSIDE an <expan> reading (Plautus' Casina, four
    #   lines: <expan><abbr>lustratu's</abbr><ex>lustratus es</ex></expan>)
    #   is the other reading, never part of the expansion: the expansion
    #   shows, the printed form rides the annotation as "abbr".
    #   Inline-layer spans see the shown reading only. The P4 fallback
    #   (below) does not apply the rule: no file it reads carries a
    #   two-reading <choice> inside a passage (census 2026-12-26 over every
    #   choice-bearing file of perseus-greek/-latin, first1k-greek, pta and
    #   formulae-open).
    # - <lb>, <pb>, <milestone> carry no text; each contributes a single
    #   space so words never fuse across a break (harmless under collapsing).
    # - Whitespace runs collapse to one space; ends are stripped; NFC via
    #   Nabu::Normalize.nfc at this boundary. Units left empty after cleaning
    #   are skipped, but a document yielding zero passages is a ParseError.
    # - text_normalized is minted by Passage.new itself (P6-4): the
    #   per-language search form via Normalize.search_form — marks stripped,
    #   downcased, grc final-sigma / lat v-u,j-i rules; conventions.md §9.
    #   The parser passes only the pristine NFC text.
    #
    # == Upstream quirks (verified against test/fixtures/perseus/)
    #
    # - div[@type="edition"]/@n carries the full CTS edition urn; it is
    #   cross-checked against the caller-supplied urn (mismatch → ParseError).
    # - The Homeric Hymns files carry over-escaped patterns straight from the
    #   upstream conversion: matchPattern="(\\w+)" and \'$1\' in the
    #   replacementPattern — literal backslashes. Group counting and leaf
    #   detection tolerate both spellings.
    # - Structural, NON-citeable divs exist: Ausonius wraps its lines in
    #   div[@subtype="section"], yet the refsDecl cites lines flat by @n
    #   (":1", never ":21.1"). Hence the subtype-must-match-a-unit-name rule.
    # - Two schema vintages: current epidoc RNG vs 8.19 + schematron PI
    #   (Ausonius). No parser impact; both use the TEI namespace.
    # - Secondary legacy refsDecls (bare <refState>, n="TEI.2") sit next to
    #   the CTS one; they contain no cRefPattern and are ignored.
    # - <head> elements appear inside edition/structural divs but outside the
    #   citation units, so they are naturally excluded from passage text.
    # - Editorial <milestone unit="card|Para|para"/> markers appear INSIDE
    #   citation units (mixed content); see the space rule above.
    #
    # == P4 fallback (P9-2) — legacy pre-P5 TEI
    #
    # A third acceptance strategy for the pre-P5 Perseus vintage (167
    # perseus-latin files at census): documents with NO citation root div and
    # NO CTS cRefPattern — either true TEI P4 (<TEI.2> DOCTYPE, unnamespaced,
    # numbered <div1>/<div2> containers, undefined ISO entities) or P5-
    # namespace conversions that kept the legacy <refState>-only refsDecl
    # (body = <div type="book"> containers + <milestone unit="chapter|
    # section" n=".."/> streams). It engages when — and ONLY when — the
    # subtype pass raised its "no div[@type=...] found" error (an error the
    # structural retry never handles, so the two strategies trigger on
    # disjoint shapes) AND the header declared no usable cRefPattern: a P5
    # document without an edition div (the first1k commentary class) makes
    # the fallback DECLINE and the original error re-raise byte-identical.
    #
    # The legacy declarations are NOT trusted for citation: the census shows
    # them contradicting the body wholesale (phi0692 declares
    # book.chapter.section over lb-numbered verse; stoa0045 declares the same
    # over letter divs), so citation is minted from the body itself, on a
    # three-rung ladder where each rung runs only if the previous minted
    # nothing:
    #
    # 1. Containers + milestones. Every body div/div1..div9 is a citation
    #    container; its component is @n, else @type + 1-based ordinal among
    #    same-type siblings ("poem2"), else "d" + ordinal. Milestones with
    #    @unit and non-empty @n segment WITHIN the innermost container: units
    #    form a hierarchy in first-appearance order (Livy: chapter before
    #    section), a milestone clears all deeper components, and any div
    #    boundary clears them all. Citation = div path + set milestone
    #    components, dot-joined; text accumulating while at least one
    #    component is set flushes at every boundary; consecutive flushes with
    #    the SAME citation merge (a boundary that does not change the
    #    citation did not create a new unit) — a NON-adjacent repeat is
    #    upstream's (8 files at census, e.g. Cato's praefatio div labeled
    #    chapter n="1" beside the real one) and is kept under the numbering
    #    rule (Nabu::Document: ".2", stated on the document) rather than
    #    costing the document.
    # 2. Numbered <lb n/> marks as per-line citation (Appendix Vergiliana
    #    verse: no divs, no milestones, lines as lb marks).
    # 3. Bare <p> ordinals, 1-based over ALL p elements in body order
    #    (Boethius tractates: no apparatus at all; empty p's keep their
    #    ordinal and mint nothing).
    #
    # All rungs share the P5 text discipline (notes dropped, breaks space,
    # whitespace collapsed, NFC) plus two P4-specific rules: <head> subtrees
    # are dropped (title apparatus, and the P5 pass excludes them
    # structurally anyway), and undefined entity references — the P4 DTD is
    # never fetched — resolve through a fixed table of the ISO Latin-1/pub
    # names observed at census (&aelig; &mdash; ...; unknown names become a
    # space so words never fuse). No urn cross-check is possible: P4 bodies
    # carry no edition urn, the caller-supplied urn is authoritative.
    #
    # FROZEN-URN SAFETY: same argument as the structural retry — the fallback
    # runs strictly after the unchanged first pass raised, so every document
    # that parses cleanly today never reaches it; quarantined documents never
    # entered the catalog. (Verified read-only against the live catalog; see
    # the P9-2 worklog entry.)
    #
    # == Milestone retry — a div citation declared over a milestone body
    #
    # Some P5 files declare a div citation (cRefPattern div/div[@n]) over a
    # citation root whose body is cited by milestones instead (Cicero's
    # Cato Maior, De amicitia and De officiis in English, perseus-eng1:
    # upstream added a citeStructure on milestones to the header and kept
    # the old cRefPattern). When BOTH the subtype pass and the structural
    # retry find no citable unit, the P4 containers rung cites the body —
    # the citation-root div minting no component, its numbered inner divs
    # (books) and its milestones (chapter, section) the citation — under
    # the numbering rule. A body without a single citation milestone keeps
    # the combined quarantine message. Same frozen-urn argument: only files
    # that fail today reach it.
    #
    # == Public API
    #
    #   Nabu::Adapters::EpidocParser.new.parse(
    #     source,                    # String file path, or an open IO
    #     urn: "urn:cts:...",        # CTS edition urn (caller knows it)
    #     language: "grc",           # BCP-47, from the edition slug
    #     title: "Hymn 13 ...",      # optional; __cts__.xml is adapter territory
    #     canonical_path: "...",     # required only for IOs without #path
    #     division_types: ["edition"] # body divs accepted as the citation root
    #   ) # => Nabu::Document
    #
    # == division_types (P7-4)
    #
    # English translation files anchor their body in div[@type="translation"]
    # where original-language editions use div[@type="edition"]. Acceptance is
    # a PER-PARSE parameter, not a global widening, because composite
    # original-language files exist that embed a translation div NEXT TO their
    # edition div (3 in canonical-greekLit) — under the default ["edition"]
    # those parse byte-identically to before, the frozen-urn standard. The
    # Perseus adapter passes ["translation", "edition"] for translation refs
    # (785 of 786 perseus-eng files use "translation"; one uses "edition"; none
    # carries both, verified against the 2026-07-03 snapshot).
    class EpidocParser < StreamingTeiParser
      # One citable unit as extracted from the stream: citation is the dotted
      # path (e.g. "2", "1.7"), text is cleaned NFC content, annotations the
      # inline layers mined beside it (InlineLayer; {} when none).
      Unit = Data.define(:citation, :text, :annotations)
      private_constant :Unit

      # == Inline layers (passage annotations)
      #
      # The text rules above flatten inline markup; the markup itself is
      # mined here, beside the text, so the leaf text stays byte-identical.
      # Each layer is a list in document order (by span START), omitted
      # when empty:
      #
      #   "entities" [{ "type", "text", "key", "ref", "subtype" }]
      #       persName → "person", placeName → "place", name → its @type
      #       (person/pers → "person", place → "place", else verbatim —
      #       ethnic, group, title…; untyped → "name"). "key" is @key
      #       VERBATIM: Perseus mixes TGN ids ("tgn,7002677"), its own
      #       gazetteer names ("perseus,Athens"), TLG author ids on the
      #       Greek Anthology's attributions ("tlg-1589") and Morpheus
      #       analyses on some dialogue speakers — the shape is upstream's,
      #       never guessed into a namespace. "ref" is @ref, or @n when @n
      #       is a URN (the Homer Multitext's urn:cite:hmt:pers.* ids;
      #       numeric @n is line furniture). "subtype" is @type on
      #       persName/placeName (region, river…).
      #   "notes"    [{ "text", "type", "resp" }] — the <note> subtrees the
      #       text drops. Everything nested in a note (names, foreign
      #       words, quotations) belongs to the note: it is the editor's
      #       apparatus, not the work's, so it reaches no other layer.
      #   "foreign"  [{ "lang", "text" }] — @xml:lang verbatim.
      #   "quotes"   [{ "text", "type", "lang" }] — <q> and <quote>.
      #
      # Span text follows the leaf discipline (breaks space, whitespace
      # collapses, NFC); a span left empty is skipped. DECLARED: mentioned
      # places are not a document's place-axis claim (the axis records
      # where a text was made or found), and TGN is not a held gazetteer —
      # the keys ride verbatim for a future join, the source's places
      # posture stays unplaced.
      class InlineLayer
        ENTITY_TYPES = { "persName" => "person", "placeName" => "place" }.freeze
        NAME_TYPES = { "person" => "person", "pers" => "person", "place" => "place" }.freeze
        TRACKED = %w[persName placeName name foreign q quote note].freeze
        LAYERS = { "note" => "notes", "foreign" => "foreign", "q" => "quotes", "quote" => "quotes" }.freeze

        Span = Struct.new(:name, :depth, :order, :fields, :buffer, keyword_init: true)
        private_constant :Span

        def initialize
          @open = []
          @done = []
          @order = 0
        end

        # A tracked element opened at +depth+. Nothing opens inside a note:
        # its whole subtree is the note's text.
        def start(name, depth:, attributes:)
          return unless TRACKED.include?(name)
          return if @open.any? { |span| span.name == "note" }

          @order += 1
          @open << Span.new(name: name, depth: depth, order: @order, fields: fields_for(name, attributes),
                            buffer: +"")
        end

        def finish(name, depth:)
          span = @open.last
          return unless span && span.name == name && span.depth == depth

          @open.pop
          text = span.buffer.gsub(/[[:space:]]+/, " ").strip
          return if text.empty?

          text = Normalize.nfc(text)
          layer = LAYERS.fetch(name, "entities")
          record = layer == "entities" ? { "type" => span.fields["type"], "text" => text } : { "text" => text }
          @done << [span.order, layer, record.merge(span.fields)]
        end

        # The attributes a span reads, off a Reader node.
        def self.attributes_of(node)
          { "key" => node.attribute("key"), "ref" => node.attribute("ref"), "n" => node.attribute("n"),
            "type" => node.attribute("type"), "resp" => node.attribute("resp"),
            "lang" => node.attribute("xml:lang") || node.attribute("lang") }
        end

        # +value+ reaches every open span — or, inside a <choice>, only the
        # spans opened deeper than +above+ (inside the reading being read)
        # and shallower than +below+ (the shown reading handed up when its
        # choice closes; ChoiceStack).
        def text(value, above: nil, below: nil)
          @open.each do |span|
            next if above && span.depth <= above
            next if below && span.depth >= below

            span.buffer << value
          end
        end

        def break!(above: nil)
          text(" ", above: above)
        end

        # The number of spans opened so far — a segment boundary's mark for
        # #take_segments.
        attr_reader :order

        # The completed spans as one annotation hash per segment, each span
        # in the segment it opened in: +bounds+ holds #order at each
        # segment's start, ascending. Resets the completed set.
        def take_segments(bounds)
          segments = Array.new(bounds.size) { {} }
          @done.sort_by(&:first).each do |order, layer, record|
            index = bounds.rindex { |bound| bound < order } || 0
            (segments[index][layer] ||= []) << record
          end
          @done = []
          segments
        end

        # The completed spans as annotation layers; resets the completed set
        # (open spans keep accumulating — a P4 segment boundary may fall
        # inside one).
        def take
          spans = @done.sort_by(&:first)
          @done = []
          spans.each_with_object({}) do |(_order, layer, record), result|
            (result[layer] ||= []) << record
          end
        end

        private

        def fields_for(name, attributes)
          case name
          when "persName", "placeName"
            fields = { "type" => ENTITY_TYPES.fetch(name) }.merge(identity(attributes))
            fields.merge("subtype" => attributes["type"]).compact
          when "name"
            type = attributes["type"]
            { "type" => type.nil? || type.empty? ? "name" : NAME_TYPES.fetch(type, type) }
              .merge(identity(attributes)).compact
          when "note" then { "type" => attributes["type"], "resp" => attributes["resp"] }.compact
          when "foreign" then { "lang" => attributes["lang"] }.compact
          else { "type" => attributes["type"], "lang" => attributes["lang"] }.compact
          end
        end

        def identity(attributes)
          n = attributes["n"]
          { "key" => attributes["key"], "ref" => attributes["ref"] || (n if n&.start_with?("urn:")) }
        end
      end
      private_constant :InlineLayer

      # The open <choice> elements of one capture (file header, "<choice>"),
      # innermost last. The streaming walk cannot know which reading wins
      # until the choice closes, so each child's text collects apart and the
      # shown reading is handed to the enclosing sink at close. +drops+ is
      # the extraction's drop depth (open <note>s) when the choice opened:
      # a branch collects text only at that drop level, so a note inside a
      # reading stays out of it.
      #
      # A bare <expan> (outside any <choice>) that wraps its printed <abbr>
      # (Cicero, Plautus: <expan><abbr>A.</abbr><ex>Auli</ex></expan>) is
      # read as an IMPLICIT choice: everything but the <abbr> is the
      # expansion reading, the <abbr> the other. A bare <expan> without an
      # <abbr> reads exactly as before (one reading, no record).
      class ChoiceStack
        Frame = Struct.new(:depth, :drops, :branches, :current, :nested, :implicit, keyword_init: true)
        Branch = Struct.new(:name, :buffer, keyword_init: true)
        private_constant :Frame, :Branch

        attr_reader :records

        def initialize
          @frames = []
          @records = []
        end

        def active? = !@frames.empty?

        # The depth of the innermost open choice (nil outside any).
        def depth = @frames.last&.depth

        def open(depth:, drops:, implicit: false)
          frame = Frame.new(depth: depth, drops: drops, branches: [], current: nil, implicit: implicit)
          if implicit
            frame.current = Branch.new(name: "expan", buffer: +"")
            frame.branches << frame.current
          end
          @frames << frame
        end

        # Is an element at +depth+ a reading of an explicit <choice>?
        def reading_slot?(depth)
          frame = @frames.last
          !frame.nil? && !frame.implicit && depth == frame.depth + 1
        end

        # An element starting at +depth+: a DIRECT child of the innermost
        # choice opens a reading (an empty one is a reading with no text).
        # An <abbr> directly inside an <expan> reading is the other reading,
        # never part of the expansion (Casina, Leo: <expan><abbr>lustratu's
        # </abbr><ex>lustratus es</ex></expan>): it collects apart.
        def element_start(name, depth:, empty:)
          frame = @frames.last
          return unless frame
          return nest_abbr(frame) if name == "abbr" && !empty && depth == abbr_depth(frame) &&
                                     frame.current&.name == "expan"
          return if frame.implicit || depth != frame.depth + 1

          branch = Branch.new(name: name, buffer: +"")
          frame.branches << branch
          frame.current = branch unless empty
        end

        # An end at a direct child's depth closes the open reading.
        def element_end(depth)
          frame = @frames.last
          return unless frame

          if frame.nested && depth == abbr_depth(frame)
            frame.branches << frame.nested
            frame.nested = nil
          end
          frame.current = nil if frame.current && !frame.implicit && depth == frame.depth + 1
        end

        def closes?(name, depth)
          frame = @frames.last
          !frame.nil? && frame.depth == depth && name == (frame.implicit ? "expan" : "choice")
        end

        # Text inside the innermost choice: into the open reading at the
        # choice's own drop level; whitespace between readings is layout
        # and goes nowhere.
        def append(value, drops:)
          frame = @frames.last
          reading = frame.nested || frame.current
          reading.buffer << value if reading && drops == frame.drops
          nil
        end

        # Close the innermost choice: the shown reading's raw text (for the
        # enclosing sink) and, with two or more readings, its record.
        def close
          frame = @frames.pop
          branches = frame.branches
          return "" if branches.empty?

          shown = preferred(branches)
          record_choice(branches, shown) if branches.size > 1
          shown.buffer
        end

        private

        # An <abbr> is the other reading as a direct child of an <expan>:
        # a reading of an explicit choice, or the implicit choice itself.
        def abbr_depth(frame) = frame.depth + (frame.implicit ? 1 : 2)

        def nest_abbr(frame)
          frame.nested = Branch.new(name: "abbr", buffer: +"")
          nil
        end

        def preferred(branches)
          CelticLeiden::CHOICE_PREFERENCE.each do |name|
            found = branches.find { |branch| branch.name == name }
            return found if found
          end
          branches.first
        end

        def record_choice(branches, shown)
          record = { "shown" => shown.name }
          branches.each do |branch|
            record[branch.name] ||= Normalize.nfc(branch.buffer.gsub(/[[:space:]]+/, " ").strip)
          end
          @records << record
        end
      end
      private_constant :ChoiceStack

      # Citation-shape failures of the subtype pass that the structural retry
      # may honestly recover (see the file header). Everything else (malformed
      # XML, missing refsDecl, no edition div, urn mismatch) is final.
      RETRYABLE_ERRORS = [
        /citation depth mismatch/,
        /citation unit <[^>]+> is missing @n/,
        /no citable passages found/,
        /duplicate passage urn/
      ].freeze
      private_constant :RETRYABLE_ERRORS

      # The subtype pass's no-citation-root error — the P4 fallback's trigger
      # (see the file header). Disjoint from RETRYABLE_ERRORS: the structural
      # retry and the P4 fallback can never race for the same document.
      NO_DIVISION_ERROR = /: no div\[@type=.*\] found\z/
      private_constant :NO_DIVISION_ERROR

      # The no-citable-unit failure of a div pass — the milestone retry's
      # trigger when both the subtype pass and the structural retry raise it.
      NO_CITABLE_ERROR = /: no citable passages found in /
      private_constant :NO_CITABLE_ERROR

      # Raised internally by P4Extraction when the header declares a usable
      # CTS cRefPattern: the document is P5 territory and the original error
      # must stand byte-identical.
      class P4Declined < StandardError
      end
      private_constant :P4Declined

      # The default citation-root acceptance: original-language editions.
      DIVISION_TYPES = ["edition"].freeze

      # == apparatus (P154) — a per-parse list of critical-apparatus elements
      #
      # The TODO(app-crit) above, answered for the first source that
      # exercises it at scale: the Patristic Text Archive's critical
      # editions inline their apparatus (<app><lem>…</lem><rdg wit>…</rdg>
      # </app> — 11,760 <rdg> in 18 Greek editions, census 2026-11-02), so
      # concatenating mixed content would splice every variant into the
      # running text. The caller names the elements whose whole subtree is
      # apparatus (PTA: rdg, rdgGrp, witDetail, del); they contribute
      # nothing — no text, no break space, no inline-layer span (a variant's
      # names and quotations are the witness's, not the edited text's).
      # <lem> stays: it IS the edited text. A per-parse parameter like
      # division_types: the default is empty, so every existing caller's
      # extraction is byte-identical.
      NO_APPARATUS = [].freeze

      # == refsDecl scoping (P154) — which cRefPatterns are the citation scheme
      #
      # A CapiTainS header may carry several refsDecls, and only the CTS one
      # declares how THIS document is cited. The Patristic Text Archive
      # ships three more beside it — xml:id "biblical" / "pta" / "perseus",
      # cross-reference resolvers whose replacementPatterns are URLs
      # (https://www.bibelwissenschaft.de/bibelstelle/$2$3,$4/$1) and whose
      # four-group biblical matchPattern out-ranked the real one-group
      # section scheme, refusing every PTA edition ("cannot determine leaf
      # element from replacementPattern …"). So a cRefPattern counts when
      #
      #   1. it sits in refsDecl[@n='CTS'] — the scheme the CapiTainS
      #      guidelines name; or
      #   2. FALLBACK, for headers that do not label (first1k's split/ tree,
      #      two perseus-greek tlg0007 files) or label otherwise (Perseus'
      #      legacy n="NTS" twin beside the CTS decl — 7 perseus-latin
      #      phi0690 translations): its replacementPattern is an in-document
      #      #xpath(...) — a citation scheme by shape, wherever it sits.
      #
      # What the rule drops is exactly a non-CTS pattern that resolves
      # OUTSIDE the document. Census 2026-11-02 over every tree this parser
      # reads (canonical first1k-greek, perseus-greek/-latin/-anglit/
      # -farsilit): ZERO such patterns — so every existing scheme, and with
      # it every urn and passage, is byte-identical by construction; the
      # 2,062 dropped patterns are all PTA's.
      def self.citation_pattern?(refs_decl_n:, replacement:)
        refs_decl_n == "CTS" || replacement.to_s.lstrip.start_with?("#xpath(")
      end

      # Parse one edition file into a Nabu::Document with ordered Passages at
      # the lowest citation level. Raises Nabu::ParseError on malformed XML,
      # missing/empty CTS refsDecl, urn mismatch, or zero citable passages.
      #
      # +page_split+: the pages a leaf unit may run over before it is cited
      # page by page (TeiPageSplit — <unit>.p<page>, at the edition's own
      # page breaks, pb with @n and no @ed); nil, the default, never splits,
      # so every caller that does not ask reads exactly as before.
      def parse(source, urn:, language:, title: nil, canonical_path: nil, division_types: DIVISION_TYPES,
                apparatus: NO_APPARATUS, page_split: nil)
        path = resolve_canonical_path(source, canonical_path)
        @apparatus = apparatus
        @page_split = page_split
        attempt(source, path: path, urn: urn, language: language, title: title,
                        division_types: division_types, structural: false)
      rescue ParseError => e
        if RETRYABLE_ERRORS.any? { |pattern| pattern.match?(e.message) } && rewind_for_retry(source)
          structural_retry(source, path: path, urn: urn, language: language, title: title,
                                   division_types: division_types, original: e)
        elsif NO_DIVISION_ERROR.match?(e.message) && rewind_for_retry(source)
          p4_retry(source, path: path, urn: urn, language: language, title: title, original: e)
        else
          raise
        end
      end

      private

      def attempt(source, path:, urn:, language:, title:, division_types:, structural:)
        units = extract_units(source, path: path, urn: urn, division_types: division_types, structural: structural)
        build_document(units, urn: urn, language: language, title: title, path: path,
                              division_types: division_types)
      end

      def structural_retry(source, path:, urn:, language:, title:, division_types:, original:)
        attempt(source, path: path, urn: urn, language: language, title: title,
                        division_types: division_types, structural: true)
      rescue ParseError => e
        failed = ParseError.new("#{original.message}; structural retry (refsDecl replacementPattern xpath) " \
                                "also failed: #{e.message.delete_prefix("#{path}: ")}")
        raise failed unless [original, e].all? { |error| NO_CITABLE_ERROR.match?(error.message) }
        raise failed unless rewind_for_retry(source)

        milestone_retry(source, path: path, urn: urn, language: language, title: title,
                                division_types: division_types, failed: failed)
      end

      # The milestone retry (see the file header): both div passes found no
      # citable unit inside the citation root, whose body is cited by
      # milestones. The P4 containers rung cites it, the root div itself
      # minting no component; nothing minted, or a refusal, leaves +failed+.
      def milestone_retry(source, path:, urn:, language:, title:, division_types:, failed:)
        extraction = nil
        units = with_io(source) do |io|
          extraction = P4Extraction.new(reader: Nokogiri::XML::Reader(io, path), path: path, mode: :containers,
                                        declines: false, root_types: division_types)
          extraction.call
        end
        raise failed if units.empty? || !extraction.milestones_seen

        build_document(units, urn: urn, language: language, title: title, path: path,
                              division_types: division_types, number_duplicates: true)
      rescue Nokogiri::XML::SyntaxError, ParseError
        raise failed
      end

      # The P4 fallback ladder (see the file header): each rung re-reads the
      # document and runs only if the previous one minted nothing. A usable
      # cRefPattern in the header raises P4Declined out of the first read —
      # the original P5 error stands byte-identical.
      def p4_retry(source, path:, urn:, language:, title:, original:)
        P4Extraction::MODES.each_with_index do |mode, index|
          break if index.positive? && !rewind_for_retry(source)

          units = extract_p4_units(source, path: path, mode: mode)
          next if units.empty?

          return build_document(units, urn: urn, language: language, title: title, path: path,
                                       number_duplicates: true)
        end
        raise ParseError, "#{path}: no citable passages found by any rung (numbered divs/milestones, " \
                          "lb lines, p ordinals)"
      rescue P4Declined
        raise original
      rescue ParseError => e
        raise ParseError, "#{original.message}; P4 retry (legacy numbered-div/milestone citation) " \
                          "also failed: #{e.message.delete_prefix("#{path}: ")}"
      end

      # The second extractor: the skeleton's #extract binds the one
      # #extraction_class, so the P4 rung opens its own Reader over the
      # shared IO seam (same malformed-XML wording).
      def extract_p4_units(source, path:, mode:)
        with_io(source) do |io|
          P4Extraction.new(reader: Nokogiri::XML::Reader(io, path), path: path, mode: mode).call
        end
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # The retry re-reads the document: trivially possible for a file path,
      # possible for rewindable IOs, impossible for streams (the original
      # error stands).
      def rewind_for_retry(source)
        return true if source.is_a?(String)
        return false unless source.respond_to?(:rewind)

        begin
          source.rewind
          true
        rescue SystemCallError, IOError
          false
        end
      end

      def extract_units(source, path:, urn:, division_types:, structural:)
        extract(source, path: path, urn: urn, division_types: division_types, structural: structural,
                        apparatus: @apparatus || NO_APPARATUS, page_split: @page_split)
      end

      def extraction_class = Extraction

      def build_document(units, urn:, language:, title:, path:, division_types: DIVISION_TYPES,
                         number_duplicates: false)
        document = Document.new(urn: urn, language: language, title: title, canonical_path: path,
                                number_duplicate_passages: number_duplicates)
        units.each_with_index do |unit, sequence|
          document << Passage.new(
            urn: "#{urn}:#{unit.citation}",
            language: language,
            text: unit.text,
            annotations: unit.annotations,
            sequence: sequence
          )
        end
        if document.empty?
          raise ParseError, "#{path}: no citable passages found in #{Extraction.divisions_label(division_types)}"
        end

        document
      rescue ValidationError => e
        # Domain-level refusals (duplicate citation @n, invalid text, ...) are
        # parse problems of THIS document: quarantine, don't abort the batch.
        raise ParseError, "#{path}: #{e.message}"
      end

      # The single-pass Reader state machine. Header phase records
      # cRefPatterns; body phase tracks the div stack and captures the text of
      # leaf citation units.
      class Extraction < StreamingTeiParser::Walker
        DROPPED_ELEMENTS = %w[note].freeze
        BREAK_ELEMENTS = %w[lb pb milestone].freeze

        CRefPattern = Data.define(:unit, :depth, :replacement)
        Scheme = Data.define(:depth, :leaf_element, :unit_names, :deepest_unit)
        Capture = Struct.new(:name, :citation, :depth, :buffer, :drop_depths, :inline, :mute_depths, :choices,
                             :pages, keyword_init: true)
        # One xpath step of the structural scheme: the element names it
        # selects (one, or a "*[self::tei:a or self::tei:b]" union), axis
        # (:child for /, :desc for //), the citation component it binds
        # ($k → k, nil for structural steps), and literal attribute
        # predicates it requires (e.g. {"subtype" => "fragment"}).
        Step = Data.define(:names, :axis, :binds, :predicates)
        StructuralScheme = Data.define(:steps)
        private_constant :CRefPattern, :Scheme, :Capture, :Step, :StructuralScheme

        # Structural-frame state marking a subtree that can no longer match
        # any step (a broken child-axis chain — xpath would select nothing
        # below it).
        DEAD = -1
        private_constant :DEAD

        # "div[@type=\"translation\"] or div[@type=\"edition\"]" — the error
        # vocabulary for whichever citation roots a parse accepts. With the
        # default single type this renders the exact pre-P7-4 message.
        def self.divisions_label(division_types)
          division_types.map { |type| "div[@type=\"#{type}\"]" }.join(" or ")
        end

        def initialize(reader:, path:, urn:, division_types: DIVISION_TYPES, structural: false,
                       apparatus: NO_APPARATUS, page_split: nil)
          super(reader: reader, path: path)
          @urn = urn
          @apparatus = apparatus
          @page_split = TeiPageSplit.rule(page_split)
          @page = nil # the edition's current printed page (the last primary pb @n)
          @division_types = division_types
          @structural = structural
          @patterns = []
          @div_stack = []
          @frames = [] # structural mode: one frame per open element inside the edition
          @in_edition = false
          @edition_seen = false
          @capture = nil
          @units = []
        end

        def call
          @reader.each { |node| process(node) }
          raise ParseError, "#{@path}: no #{self.class.divisions_label(@division_types)} found" unless @edition_seen

          @units
        end

        private

        def start_element(node)
          name = local_name(node)
          return captured_start(node, name) if @capture

          @page = node.attribute("n") if @page_split && @in_edition && primary_page_break?(node, name)
          if name == "cRefPattern"
            record_pattern(node)
          elsif name == "refsDecl"
            @refs_decls_seen = (@refs_decls_seen || 0) + 1
            @refs_decl_n = node.attribute("n") unless node.empty_element?
          elsif name == "refState"
            (@ref_states ||= []) << node.attribute("unit")
          elsif name == "div" && @division_types.include?(node.attribute("type"))
            enter_edition(node)
          elsif @structural
            structural_start(node, name) if @in_edition
          elsif name == "div"
            start_div(node)
          elsif leaf_start?(name)
            start_leaf(node)
          end
        end

        def end_element(node)
          name = local_name(node)
          if @capture
            captured_end(node, name)
          elsif name == "refsDecl"
            @refs_decl_n = nil
          elsif @structural
            # END_ELEMENT only fires for non-empty elements — exactly the ones
            # structural_start pushed a frame for.
            structural_end if @in_edition
          elsif name == "div"
            entry = @div_stack.pop
            @in_edition = false if entry && entry[:edition]
          end
        end

        def text_node(node)
          return unless @capture
          return unless @capture.mute_depths.empty?

          emit(node.value.to_s)
        end

        # Text (or a break's space) into the capture: the buffer outside
        # any <choice>, the open reading inside one (ChoiceStack). Spans
        # outside an open choice wait for its shown reading.
        def emit(value)
          choices = @capture.choices
          @capture.inline.text(value, above: choices.depth)
          if choices.active?
            choices.append(value, drops: @capture.drop_depths.size)
          elsif @capture.drop_depths.empty?
            @capture.buffer << value
          end
        end

        # -- header: refsDecl -------------------------------------------------

        def record_pattern(node)
          return unless EpidocParser.citation_pattern?(refs_decl_n: @refs_decl_n,
                                                       replacement: node.attribute("replacementPattern"))

          match = node.attribute("matchPattern")
          @patterns << CRefPattern.new(
            unit: node.attribute("n"),
            # Capture-group count = citation depth. Tolerates the over-escaped
            # Homeric Hymns spelling "(\\w+)" — see file header.
            depth: match ? match.scan(/(?<!\\)\(/).size : 0,
            replacement: node.attribute("replacementPattern")
          )
        end

        def scheme
          @scheme ||= build_scheme
        end

        def build_scheme
          return ref_state_scheme if usable_patterns.empty? && !(@ref_states || []).empty?

          deepest = deepest_pattern
          leaf = deepest.replacement.to_s.scan(/tei:([A-Za-z][\w.-]*)/).flatten.last
          unless leaf
            raise ParseError,
                  "#{@path}: cannot determine leaf element from replacementPattern #{deepest.replacement.inspect}"
          end

          Scheme.new(depth: deepest.depth, leaf_element: leaf,
                     unit_names: usable_patterns.map(&:unit).compact, deepest_unit: deepest.unit)
        end

        # -- body: div tracking and leaf capture (subtype pass) ---------------

        def start_div(node)
          if @in_edition && leaf_div?(node)
            begin_capture(node, node.attribute("n"))
          else
            push_div(node, edition: false, citation: @in_edition && citation_div?(node))
          end
        end

        def enter_edition(node)
          # Force refsDecl validation before any body work.
          @structural ? structural_scheme : scheme
          actual = node.attribute("n")
          # A PRESENT @n must match; a nil @n is the P4-era header shape
          # (angLit's Klaeber Beowulf, P95-4) — the file's identity is the
          # repo layout the caller already resolved, and legacy editions
          # never stamped the urn on the div. Only a contradicting claim
          # is damage.
          if actual && actual != @urn
            raise ParseError, "#{@path}: edition urn mismatch: expected #{@urn.inspect}, " \
                              "div[@type=\"#{node.attribute('type')}\"]/@n is #{actual.inspect}"
          end

          @edition_seen = true
          return if node.empty_element?

          @in_edition = true
          if @structural
            @frames << { state: 0, component: nil, edition: true }
          else
            push_div(node, edition: true, citation: false)
          end
        end

        def push_div(node, edition:, citation:)
          return if node.empty_element?

          @div_stack << { n: node.attribute("n"), edition: edition, citation: citation }
        end

        # A div is a citation level only when its @subtype names a cRefPattern
        # unit — structural divs (Ausonius' subtype="section") fail this.
        def citation_div?(node)
          scheme.unit_names.include?(node.attribute("subtype"))
        end

        def leaf_div?(node)
          return false unless scheme.leaf_element == "div"

          subtype = node.attribute("subtype")
          # deepest_unit nil is the refState rung's any-of marker (its
          # alternative schemes are all depth-1); cRefPattern schemes
          # always carry a concrete deepest unit.
          scheme.deepest_unit.nil? ? scheme.unit_names.include?(subtype) : subtype == scheme.deepest_unit
        end

        def leaf_start?(name)
          @in_edition && scheme.leaf_element != "div" && name == scheme.leaf_element
        end

        def start_leaf(node)
          begin_capture(node, node.attribute("n"))
        end

        def begin_capture(node, leaf_n)
          begin_capture_at(node, citation_components(node, leaf_n))
        end

        def begin_capture_at(node, components)
          citation = components.join(".")
          return if node.empty_element? # nothing to capture; empty unit → skipped

          @capture = Capture.new(name: local_name(node), citation: citation, depth: node.depth, buffer: +"",
                                 drop_depths: [], mute_depths: [], inline: InlineLayer.new,
                                 choices: ChoiceStack.new, pages: @page_split ? [[@page, 0, 0, 0]] : nil)
        end

        # The edition's own page break: a pb with @n and no @ed (a pb with
        # @ed marks another edition's pagination beside it).
        def primary_page_break?(node, name)
          name == "pb" && !blank?(node.attribute("n")) && blank?(node.attribute("ed"))
        end

        # A page boundary inside the capture (TeiPageSplit): where the
        # page's text starts in the buffer, and the inline spans and choice
        # records made before it. A break inside a dropped note or an open
        # choice is no boundary.
        def page_break(node, name)
          return unless @capture.pages && primary_page_break?(node, name)
          return unless @capture.drop_depths.empty? && !@capture.choices.active?

          @page = node.attribute("n")
          @capture.pages << [@page, @capture.buffer.length, @capture.inline.order, @capture.choices.records.size]
        end

        def citation_components(node, leaf_n)
          components = @div_stack.select { |entry| entry[:citation] }.map { |entry| entry[:n] } << leaf_n
          if components.any? { |component| component.nil? || component.empty? }
            raise ParseError, "#{@path}: citation unit <#{local_name(node)}> is missing @n"
          end
          unless components.size == scheme.depth
            raise ParseError, "#{@path}: citation depth mismatch: refsDecl declares #{scheme.depth} " \
                              "component(s), found #{components.size} (#{components.inspect})"
          end

          components
        end

        # -- body: strict xpath matching (structural retry) -------------------
        #
        # One frame per open element inside the edition div; frame[:state] is
        # the number of xpath steps matched by the chain of ancestors (DEAD
        # when a child-axis step broke), frame[:component] the citation value
        # this element bound. Greedy: the first element that can match the
        # next step does; ambiguous re-anchoring under descendant axes is not
        # explored (unneeded by any observed refsDecl shape).

        def structural_start(node, name)
          state = @frames.last ? @frames.last[:state] : DEAD
          step = state == DEAD ? nil : structural_scheme.steps[state]
          frame = { state: DEAD, component: nil }

          if step && step_matches?(step, node, name)
            return structural_match(node, step, state, frame)
          elsif step && step.axis == :desc
            frame[:state] = state # descendants may still match this step
          end

          @frames << frame unless node.empty_element?
        end

        def structural_match(node, step, state, frame)
          return begin_capture_at(node, structural_components(node)) if state == structural_scheme.steps.size - 1

          frame[:state] = state + 1
          frame[:component] = node.attribute("n") if step.binds
          @frames << frame unless node.empty_element?
        end

        # A step matches when the element name agrees, every literal
        # predicate holds, and — for $-bound steps — @n is present (an
        # element without @n is not selected by [@n='...']; it is structural
        # noise, exactly as an xpath engine would treat it).
        def step_matches?(step, node, name)
          return false unless step.names.include?(name)
          return false if step.binds && blank?(node.attribute("n"))

          step.predicates.all? { |attribute, value| node.attribute(attribute) == value }
        end

        def structural_components(node)
          @frames.filter_map { |frame| frame[:component] } << node.attribute("n")
        end

        def structural_end
          frame = @frames.pop
          @in_edition = false if frame && frame[:edition]
        end

        def structural_scheme
          @structural_scheme ||= build_structural_scheme
        end

        # Derive the strict step list from the deepest cRefPattern's
        # replacementPattern. The prefix (/tei:TEI/tei:text/tei:body and the
        # unbound div step naming the edition) is dropped — the streaming
        # pass anchors at div[@type="edition"] regardless.
        #
        # The citation depth is what the xpath binds. A matchPattern with
        # MORE groups than that is a validation regex counting groups the
        # resolver never substitutes: nested optional groups for appendix
        # ids (Perseus' 2026-12 English of Cicero's letters, one letter id
        # "1_5" under "([0-9]+_[0-9]+[a-z]?(_[0-9]+(_[0-9]+)?)?)"), or a
        # two-group pattern over a one-level section xpath (the Topica,
        # whose citeStructure agrees: one level). An xpath binding MORE
        # components than the matchPattern can capture stays an error.
        # Only documents the subtype pass already refused reach this.
        def build_structural_scheme
          deepest = deepest_pattern
          steps = parse_xpath_steps(deepest.replacement.to_s)
          steps.shift while steps.first && structural_prefix?(steps.first, %w[TEI text body])
          steps.shift if steps.first && structural_prefix?(steps.first, %w[div]) && steps.size > 1

          binds = steps.map(&:binds).compact
          unless steps.any? && steps.last.binds && binds == (1..binds.size).to_a
            raise ParseError, "#{@path}: replacementPattern #{deepest.replacement.inspect} does not bind " \
                              "citation components $1..$n in order along its xpath"
          end
          if binds.size > deepest.depth
            raise ParseError, "#{@path}: replacementPattern binds #{binds.size} component(s) but " \
                              "matchPattern declares #{deepest.depth}"
          end

          StructuralScheme.new(steps: steps)
        end

        def structural_prefix?(step, names)
          step.names.size == 1 && names.include?(step.names.first) && step.binds.nil?
        end

        # One step: "/" or "//", then a name test — "tei:name", or the name
        # union "*[self::tei:a or self::tei:b]" — then literal predicates.
        XPATH_NAME = "tei:[A-Za-z][\\w.-]*"
        XPATH_STEP = %r{(/{1,2})(#{XPATH_NAME}|\*\[self::#{XPATH_NAME}(?: or self::#{XPATH_NAME})*\])((?:\[[^\]]*\])*)}
        private_constant :XPATH_NAME, :XPATH_STEP

        def parse_xpath_steps(raw)
          inner = raw.gsub("\\'", "'")[/#xpath\((.*)\)/m, 1]
          raise ParseError, "#{@path}: cannot parse replacementPattern #{raw.inspect} as an #xpath(...)" unless inner

          parsed = inner.scan(XPATH_STEP)
          unless parsed.map(&:join).join == inner
            raise ParseError, "#{@path}: unsupported replacementPattern xpath #{inner.inspect}"
          end

          parsed.map do |axis, name_test, preds|
            binds, predicates = parse_predicates(preds, context: inner)
            Step.new(names: name_test.scan(/tei:([A-Za-z][\w.-]*)/).flatten, axis: axis == "//" ? :desc : :child,
                     binds: binds, predicates: predicates)
          end
        end

        def parse_predicates(preds, context:)
          pairs = preds.scan(/\[@([\w:]+)=['"]([^'"\]]*)['"]\]/)
          unless pairs.map { |attribute, value| "[@#{attribute}='#{value}']" }.join == preds ||
                 pairs.map { |attribute, value| "[@#{attribute}=\"#{value}\"]" }.join == preds
            raise ParseError, "#{@path}: unsupported predicate #{preds.inspect} in replacementPattern " \
                              "xpath #{context.inspect}"
          end

          binds = nil
          predicates = {}
          pairs.each do |attribute, value|
            if value =~ /\A\$(\d+)\z/
              unless attribute == "n"
                raise ParseError, "#{@path}: citation component bound to @#{attribute} (not @n) in " \
                                  "replacementPattern xpath #{context.inspect}"
              end
              binds = Regexp.last_match(1).to_i
            else
              predicates[attribute] = value
            end
          end
          [binds, predicates]
        end

        # The Klaeber rung (P95-4, angLit): Perseus P4-era headers declare
        # citation with bare <refState> elements while the body is already
        # P5 subtype-carded (div[@type=textpart][@subtype=card][@n]). Each
        # legacy refsDecl is an ALTERNATIVE depth-1 scheme (Beowulf's ang
        # file declares card then line; its eng twin declares line then
        # card — the owner's first live sync caught the first-wins version
        # quarantining the translation). So the rung accepts ANY declared
        # unit as the citation div (deepest_unit nil = the any-of marker
        # the leaf check honors, minted nowhere else); lines/segs that are
        # not divs simply never match. Fires ONLY where the cRefPattern
        # path had nothing — a previously-final ParseError — so no
        # existing source's scheme can shift.
        def ref_state_scheme
          units = (@ref_states || []).compact.uniq
          Scheme.new(depth: 1, leaf_element: "div",
                     unit_names: units, deepest_unit: nil)
        end

        def usable_patterns
          @usable_patterns ||= @patterns.select { |pattern| pattern.depth.positive? }
        end

        def deepest_pattern
          if usable_patterns.empty?
            raise ParseError, "#{@path}: no CTS cRefPattern found (missing or empty refsDecl in teiHeader)"
          end

          usable_patterns.max_by(&:depth)
        end

        def blank?(value)
          value.nil? || value.empty?
        end

        def captured_start(node, name)
          if @apparatus.include?(name)
            @capture.mute_depths << node.depth unless node.empty_element?
            return
          end
          return unless @capture.mute_depths.empty?

          choice_start(node, name)
          if InlineLayer::TRACKED.include?(name) && !node.empty_element?
            @capture.inline.start(name, depth: node.depth, attributes: InlineLayer.attributes_of(node))
          end
          if DROPPED_ELEMENTS.include?(name)
            @capture.drop_depths << node.depth unless node.empty_element?
          elsif BREAK_ELEMENTS.include?(name)
            emit(" ")
            page_break(node, name)
          end
          # Any other nested markup (<p>, <q>, <foreign>, ...) keeps its text:
          # the text nodes stream past and accumulate via #text_node.
        end

        # A reading of the innermost open choice, and/or a new choice.
        def choice_start(node, name)
          empty = node.empty_element?
          choices = @capture.choices
          bare_expan = name == "expan" && !empty && !choices.reading_slot?(node.depth)
          choices.element_start(name, depth: node.depth, empty: empty)
          drops = @capture.drop_depths.size
          choices.open(depth: node.depth, drops: drops) if name == "choice" && !empty
          choices.open(depth: node.depth, drops: drops, implicit: true) if bare_expan
        end

        # A closing choice hands its shown reading to the enclosing sink and
        # to the spans opened between it and the enclosing choice.
        def choice_end(node, name)
          choices = @capture.choices
          return choices.element_end(node.depth) unless choices.closes?(name, node.depth)

          shown = choices.close
          @capture.inline.text(shown, above: choices.depth, below: node.depth)
          if choices.active?
            choices.append(shown, drops: @capture.drop_depths.size)
          elsif @capture.drop_depths.empty?
            @capture.buffer << shown
          end
        end

        def captured_end(node, name)
          if name == @capture.name && node.depth == @capture.depth
            finish_capture
          elsif !@capture.mute_depths.empty?
            @capture.mute_depths.pop if @capture.mute_depths.last == node.depth && @apparatus.include?(name)
          else
            @capture.drop_depths.pop if DROPPED_ELEMENTS.include?(name) && @capture.drop_depths.last == node.depth
            @capture.inline.finish(name, depth: node.depth)
            choice_end(node, name)
          end
        end

        def finish_capture
          return finish_pages if @capture.pages && @capture.pages.size > @page_split.pages

          finish_whole
        end

        def finish_whole
          text = @capture.buffer.gsub(/[[:space:]]+/, " ").strip
          citation = @capture.citation
          annotations = @capture.inline.take
          choices = @capture.choices.records
          annotations["choices"] = choices unless choices.empty?
          @capture = nil
          return if text.empty?

          @units << Unit.new(citation: citation, text: Normalize.nfc(text), annotations: annotations)
        end

        # A leaf over more than @page_split pages that hold text, one unit
        # per such page (TeiPageSplit); its spans and choices go to the page
        # they open on. A page left empty (a break at the unit's very start)
        # mints nothing and is not counted — what it opened rides the page
        # before it, or the first.
        def finish_pages
          pages = @capture.pages
          texts = page_texts(pages)
          kept = texts.each_index.reject { |index| texts[index].empty? }
          return finish_whole unless @page_split.split?(kept.size, @capture.buffer)

          capture = @capture
          @capture = nil
          spans = capture.inline.take_segments(kept.map.with_index { |index, at| at.zero? ? 0 : pages[index][2] })
          records = capture.choices.records
          citations = TeiPageSplit.citations(capture.citation, kept.map { |index| pages[index][0] })
          kept.each_with_index do |index, at|
            first = at.zero? ? 0 : pages[index][3]
            last = kept[at + 1] ? pages[kept[at + 1]][3] : records.size
            annotations = spans[at]
            annotations["choices"] = records[first...last] if last > first
            @units << Unit.new(citation: citations[at], text: Normalize.nfc(texts[index]), annotations: annotations)
          end
        end

        # Each page's text, cleaned as a leaf's is.
        def page_texts(pages)
          buffer = @capture.buffer
          pages.each_with_index.map do |page, index|
            following = pages[index + 1]
            buffer[page[1]...(following ? following[1] : buffer.length)].gsub(/[[:space:]]+/, " ").strip
          end
        end
      end
      private_constant :Extraction

      # One rung of the P4 fallback ladder (file header, "P4 fallback"): a
      # single streaming pass minting citation units from the body's own
      # structure — numbered container divs + milestone streams (:containers),
      # numbered lb marks (:lines), or bare p ordinals (:paragraphs). Raises
      # P4Declined the moment the header shows a usable CTS cRefPattern.
      class P4Extraction < StreamingTeiParser::Walker
        MODES = %i[containers lines paragraphs].freeze

        # Editorial milestone units (the print's cards and paragraphs, see
        # "Upstream quirks"): never a citation in the milestone retry.
        EDITORIAL_UNITS = %w[card para].freeze

        # Whether the walk met a citation milestone (the milestone retry
        # cites only a body that carries them).
        attr_reader :milestones_seen

        # <note> parity with the P5 pass; <head> is title apparatus that the
        # P5 pass excludes structurally (it sits outside citation units) but a
        # P4 container div would otherwise swallow.
        DROPPED_ELEMENTS = %w[note head].freeze
        CONTAINER_DIV = /\Adiv[1-9]?\z/
        # Undefined entity references observed at census across all 167 P4
        # files — the standard ISO Latin-1/pub names their unfetchable DTD
        # would define. Unknown names resolve to a space (words never fuse).
        ENTITIES = {
          "aelig" => "æ", "AElig" => "Æ", "oelig" => "œ", "OElig" => "Œ",
          "aacute" => "á", "Aacute" => "Á", "agrave" => "à", "acirc" => "â", "auml" => "ä",
          "eacute" => "é", "egrave" => "è", "ecirc" => "ê", "euml" => "ë", "Euml" => "Ë",
          "emacr" => "ē", "iacute" => "í", "Iacute" => "Í", "igrave" => "ì", "icirc" => "î",
          "iuml" => "ï", "Iuml" => "Ï", "oacute" => "ó", "ograve" => "ò", "ocirc" => "ô",
          "ouml" => "ö", "Ouml" => "Ö", "uacute" => "ú", "ugrave" => "ù", "ucirc" => "û",
          "uuml" => "ü", "Uuml" => "Ü", "yacute" => "ý", "yuml" => "ÿ", "ntilde" => "ñ",
          "ccedil" => "ç", "racute" => "ŕ", "mdash" => "—", "ndash" => "–", "dagger" => "†",
          "sect" => "§", "deg" => "°", "pound" => "£", "prime" => "′", "cdot" => "·",
          "lsquo" => "‘", "rsquo" => "’", "ldquo" => "“", "rdquo" => "”"
        }.freeze

        # +declines+: raise P4Declined on a usable cRefPattern (the P4
        # fallback); the milestone retry passes false. +root_types+: a body
        # div whose @type is one of these and which carries no @n is the
        # citation root, a container that mints no component.
        def initialize(reader:, path:, mode:, declines: true, root_types: [])
          super(reader: reader, path: path)
          @mode = mode
          @declines = declines
          @root_types = root_types
          @milestones_seen = false
          @body_depth = 0
          @drop_depth = 0
          @frames = [] # one per open container div: { component:, counters: }
          @counters = Hash.new(0) # ordinal fallbacks for divs directly under body
          @milestone_units = []   # hierarchy in first-appearance order
          @milestone_values = {}
          @paragraph = 0
          @in_paragraph = false
          @buffer = +""
          @segments = [] # [citation, raw text, annotations] — merged + NFC'd at the end
          @inline = InlineLayer.new
        end

        def call
          @reader.each { |node| process(node) }
          @segments.map do |citation, text, annotations|
            Unit.new(citation: citation, text: Normalize.nfc(text), annotations: annotations)
          end
        end

        private

        # The Walker dispatch plus entity references (the unfetchable P4
        # DTD's names), and text routed through #text rather than a handler.
        def process(node)
          case node.node_type
          when READER::TYPE_ELEMENT then start_element(node)
          when READER::TYPE_END_ELEMENT then end_element(node)
          when READER::TYPE_ENTITY_REFERENCE then text(ENTITIES.fetch(node.name, " "))
          when *TEXT_NODE_TYPES then text(node.value.to_s)
          end
        end

        # Spans open only while capturing (or inside a note opened then), so
        # feeding every body text node to the inline layer is safe.
        def text(value)
          @buffer << value if capturing?
          @inline.text(value) if @body_depth.positive?
        end

        def capturing?
          @body_depth.positive? && @drop_depth.zero? && citable?
        end

        def citable?
          return @in_paragraph if @mode == :paragraphs

          @frames.any? || @milestone_values.any?
        end

        def start_element(node)
          name = local_name(node)
          raise P4Declined if @declines && name == "cRefPattern" && usable_cref_pattern?(node)
          return enter_body(node) if name == "body"
          return if @body_depth.zero?

          inline_start(node, name)
          return open_drop(node) if @drop_depth.positive? || DROPPED_ELEMENTS.include?(name)

          dispatch_start(node, name)
        end

        def inline_start(node, name)
          @inline.break! if Extraction::BREAK_ELEMENTS.include?(name)
          return unless InlineLayer::TRACKED.include?(name) && !node.empty_element?
          return unless @drop_depth.zero? && capturing?

          @inline.start(name, depth: node.depth, attributes: InlineLayer.attributes_of(node))
        end

        def dispatch_start(node, name)
          if CONTAINER_DIV.match?(name) && @mode != :paragraphs
            open_container(node)
          elsif citation_milestone?(node, name)
            milestone_event(name == "lb" ? "line" : node.attribute("unit"), node.attribute("n"))
          elsif name == "p" && @mode == :paragraphs
            flush
            @paragraph += 1
            @in_paragraph = true unless node.empty_element?
          elsif Extraction::BREAK_ELEMENTS.include?(name) && capturing?
            @buffer << " "
          end
        end

        def end_element(node)
          name = local_name(node)
          if name == "body"
            flush
            @body_depth -= 1
          elsif @body_depth.zero?
            nil
          else
            body_end(node, name)
          end
        end

        def body_end(node, name)
          @inline.finish(name, depth: node.depth)
          if @drop_depth.positive?
            @drop_depth -= 1
          elsif CONTAINER_DIV.match?(name) && @mode != :paragraphs
            close_container
          elsif name == "p" && @mode == :paragraphs
            flush
            @in_paragraph = false
          end
        end

        def enter_body(node)
          @body_depth += 1 unless node.empty_element?
        end

        def open_drop(node)
          @drop_depth += 1 unless node.empty_element?
        end

        # -- containers + milestones (rungs 1 and 2) --------------------------

        def open_container(node)
          flush
          component = component_for(node)
          clear_milestones
          @frames << { component: component, counters: Hash.new(0) } unless node.empty_element?
        end

        def close_container
          flush
          @frames.pop
          clear_milestones
        end

        # Component minting (file header): @n, else @type + ordinal among
        # same-type siblings of the parent, else "d" + ordinal.
        def component_for(node)
          return nil if @frames.empty? && @root_types.include?(node.attribute("type"))

          n = node.attribute("n")
          return n unless n.nil? || n.empty?

          type = node.attribute("type").to_s
          counters = @frames.empty? ? @counters : @frames.last[:counters]
          counters[type] += 1
          type.empty? ? "d#{counters[type]}" : "#{type}#{counters[type]}"
        end

        # A milestone with @unit and non-empty @n is a citation event; on the
        # :lines rung, numbered <lb/> marks join as the pseudo-unit "line".
        def citation_milestone?(node, name)
          return false if @mode == :paragraphs
          return false if blank?(node.attribute("n"))
          return false if @root_types.any? && EDITORIAL_UNITS.include?(node.attribute("unit").to_s.downcase)

          (name == "milestone" && !blank?(node.attribute("unit"))) || (name == "lb" && @mode == :lines)
        end

        def milestone_event(unit, value)
          @milestones_seen = true
          flush
          index = @milestone_units.index(unit) || ((@milestone_units << unit).size - 1)
          @milestone_values[unit] = value
          @milestone_units[(index + 1)..].each { |deeper| @milestone_values.delete(deeper) }
        end

        def clear_milestones
          @milestone_units.clear
          @milestone_values.clear
        end

        # -- flushing ----------------------------------------------------------

        def citation
          return @paragraph.to_s if @mode == :paragraphs

          (@frames.filter_map { |frame| frame[:component] } +
            @milestone_units.filter_map { |unit| @milestone_values[unit] }).join(".")
        end

        def flush
          text = @buffer.gsub(/[[:space:]]+/, " ").strip
          @buffer = +""
          return if text.empty?

          label = citation
          # Spans completed outside any citation have no passage to ride.
          return @inline.take if label.empty?

          # A boundary that did not change the citation did not create a new
          # unit: consecutive same-citation segments merge (their inline
          # layers too). Non-adjacent repeats survive to the duplicate-urn
          # check — honest quarantine.
          annotations = @inline.take
          if @segments.last&.first == label
            @segments.last[1] << " " << text
            annotations.each { |layer, records| (@segments.last[2][layer] ||= []).concat(records) }
          else
            @segments << [label, text, annotations]
          end
        end

        def usable_cref_pattern?(node)
          match = node.attribute("matchPattern")
          match ? match.scan(/(?<!\\)\(/).size.positive? : false
        end

        def blank?(value)
          value.nil? || value.empty?
        end
      end
      private_constant :P4Extraction
    end
  end
end
