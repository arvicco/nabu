# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The shared Leiden vocabulary of the Celtic epigraphy pair (P25-1):
    # RiigEpidocParser (Gaulish, RIIG) and OghamEpidocParser (Primitive
    # Irish, OG(H)AM) are SIBLING parser families in the EDH/DDbDP sense —
    # each owns its walk and its per-source policies — but unlike those
    # streaming giants they parse SMALL corpora (428 + ~500 files, ≤70 KB
    # each; the freising DOM precedent, not the >5 MB Reader rule), and the
    # Leiden *reading-text* decisions they share are genuinely one policy,
    # so it lives here once:
    #
    # - <choice> keeps exactly ONE branch — corr > reg > lem > expan > first
    #   child (DDbDP's print-edition doctrine: the editor's accepted,
    #   regularized, expanded reading is the main text; sic/orig/rdg are
    #   apparatus). RIIG's orig/reg pairs pick reg; OG(H)AM's corr/sic pairs
    #   pick corr whichever order upstream wrote them; a choice of two
    #   <unclear> alternatives (OG(H)AM) reads the first.
    # - <gap> contributes the single GAP_MARKER regardless of extent — the
    #   marker sits exactly where the lost letters sat (fused mid-word when
    #   the damage is mid-word); the length data goes to annotations.
    # - <del> is KEPT, wrapped in Leiden double brackets ⟦…⟧ — the direction
    #   the EDH parser's per-source divergence recorded for new sources with
    #   no frozen urns (conventions §5): erased-but-legible text is reading
    #   text.
    # - <surplus> is kept wrapped in Leiden braces {…} — letters the carver
    #   cut in error, printed but excluded from the regularized reading.
    # - <supplied>/<unclear> read through; their non-whitespace grapheme
    #   counts ride as annotations ("letters restored"/"letters dotted").
    #   A walker that keeps a SuppliedBrackets prints the supplied letters
    #   in the Leiden brackets of their reason (SUPPLIED_MARKS) — θάρσ[ει]
    #   — so a restoration never reads as preserved text.
    module CelticLeiden
      GAP_MARKER = "[…]"
      CANCELLATION_OPEN = "⟦"
      CANCELLATION_CLOSE = "⟧"
      SURPLUS_OPEN = "{"
      SURPLUS_CLOSE = "}"

      # The kept branch of a <choice>, by name preference then document
      # order (see module note).
      CHOICE_PREFERENCE = %w[corr reg lem expan].freeze

      # <supplied @reason> → the Leiden brackets the print edition sets the
      # letters in (Krummrey–Panciera 1980; the EpiDoc guidelines' table):
      # lost → [ ], omitted by the carver → ⟨ ⟩. Other reasons read through
      # unmarked: subaudible and explanation are not restorations, and
      # "undefined" is EDR's and EDB's mark for letters an earlier editor
      # saw that are now gone (evidence="previouseditor", 17,636 in EDR's
      # third volume alone), which Leiden underlines rather than brackets.
      SUPPLIED_MARKS = { "lost" => %w[[ ]].freeze, "omitted" => %w[⟨ ⟩].freeze }.freeze

      # The bracket pair for a <supplied> element, or nil. +node+ is the DOM
      # element, or — for the streaming walkers (DDbDP, EDH) — the
      # Nokogiri::XML::Reader positioned on its start tag.
      def self.supplied_marks(node)
        reason = node.is_a?(Nokogiri::XML::Reader) ? node.attribute("reason") : node["reason"]
        SUPPLIED_MARKS[reason.to_s.strip]
      end

      # The bracket state of one walk, which appends the reading text to
      # the walker's line buffers. Only the OUTERMOST <supplied> is marked.
      # Its opening bracket waits for the first text with a non-blank
      # character (a bracket never opens on bare whitespace; a supplied
      # element holding only a gap or a space prints none); its closing
      # bracket goes ahead of the trailing whitespace of the buffers the
      # walker holds when the element ends — a restoration that runs over
      # a line break opens on one line and closes on the next, as the print
      # edition sets it. Two restorations with only whitespace between them
      # print as one, as an edition prints them (το[ῦ δούλου σου], not
      # το[ῦ] [δούλου] [σου]). Word-form buffers never see the brackets.
      #
      # The index joins a word across a bracket only between letters
      # (Normalize.join_split_words), so a restoration whose bracket would
      # stand between a letter and a digit or between two digits (ב[4],
      # [1]0, or beside a private-use letter such as AIO's Attic signs,
      # which the index's tokenizer keeps inside a word) is left unmarked:
      # the word must index as it did before.
      class SuppliedBrackets
        # Anything but whitespace and punctuation may sit inside an indexed
        # word (the tokenizer keeps private-use letters and some symbols —
        # I.Sicily's 𐆠 — inside one), so only those two count as free seams.
        TOKEN_CHAR = /[^\s\p{P}\p{Z}]/
        JOINABLE_BEFORE = /[\p{L}\p{M}]/
        JOINABLE_AFTER = /\p{L}/

        def initialize
          @stack = []
          @closed = nil
        end

        # Entering a <supplied> element.
        def enter(node)
          @stack.push(@stack.empty? ? { marks: CelticLeiden.supplied_marks(node), opened: false, opens: nil } : nil)
        end

        # Append +text+ to each of +buffers+, opening the pending bracket in
        # front of its first non-blank character.
        def append(text, *buffers)
          buffers = buffers.compact
          return if buffers.empty?
          return buffers.each { |buffer| buffer << text } unless text.match?(/\S/)

          outer = @stack.first
          if outer && outer[:marks] && !outer[:opened]
            outer[:opened] = true
            text = opened(outer, text, buffers) unless rejoined?(outer, buffers)
          elsif @closed
            unmark_closed(text)
          end
          @closed = nil
          buffers.each { |buffer| buffer << text }
        end

        # Leaving a <supplied> element: its closing bracket goes into each
        # of +buffers+ ahead of their trailing whitespace — or, when the
        # walker holds no line any more, into the buffers it opened in.
        def leave(*buffers)
          entry = @stack.pop
          return @closed = nil unless entry&.dig(:opens)&.any?

          buffers = buffers.compact
          buffers = entry[:opens].map(&:first) if buffers.empty?
          closes = buffers.map do |buffer|
            at = buffer.length - buffer[/\s*\z/].length
            buffer.insert(at, entry[:marks].last)
            [buffer, at]
          end
          @closed = { marks: entry[:marks], closes: closes, opens: entry[:opens],
                      lengths: buffers.map(&:length) }
        end

        private

        # The opening bracket put in front of +text+'s first non-blank
        # character, unless it would split an indexed word there.
        def opened(outer, text, buffers)
          lead = text[/\A\s*/]
          before = lead.empty? ? buffers.first&.[](-1) : " "
          return text if splits?(before, text[lead.length])

          outer[:opens] = buffers.map { |buffer| [buffer, buffer.length + lead.length] }
          "#{lead}#{outer[:marks].first}#{text[lead.length..]}"
        end

        # Join +outer+ to the restoration just closed when the same marks
        # closed in exactly these buffers and only whitespace followed (any
        # other notation the walker appended — a gap marker — prevents it):
        # the closing brackets are taken out, no opening bracket is put in.
        def rejoined?(outer, buffers)
          return false unless @closed && @closed[:marks] == outer[:marks] && same_buffers?(buffers)
          return false unless blank_since_close?

          @closed[:closes].each { |buffer, at| buffer.slice!(at) }
          outer[:opens] = @closed[:opens]
          true
        end

        # Text glued to the restoration just closed whose seam would split
        # an indexed word: that restoration loses both its brackets.
        def unmark_closed(text)
          return unless @closed[:closes].all? { |buffer, _| buffer.length == @closed[:lengths][closes_index(buffer)] }

          buffer, at = @closed[:closes].first
          return unless at.positive? && splits?(buffer[at - 1], text[0])

          @closed[:closes].each { |closing, position| closing.slice!(position) }
          @closed[:opens].each { |opening, position| opening.slice!(position) }
        end

        def closes_index(buffer) = @closed[:closes].index { |closing, _| closing.equal?(buffer) }

        def same_buffers?(buffers)
          @closed[:closes].map(&:first).map(&:object_id) == buffers.map(&:object_id)
        end

        def blank_since_close?
          @closed[:closes].each_with_index.all? do |(buffer, _), index|
            length = @closed[:lengths][index]
            buffer.length >= length && buffer[length..].match?(/\A\s*\z/)
          end
        end

        # A bracket between +before+ and +after+ would split a word the
        # index reads as one.
        def splits?(before, after)
          return false unless before&.match?(TOKEN_CHAR) && after&.match?(TOKEN_CHAR)

          !(before.match?(JOINABLE_BEFORE) && after.match?(JOINABLE_AFTER))
        end
      end

      # Upstream ISO 639-1 tags → Nabu's ISO 639-3 (conventions §4); script
      # subtags survive (la-Latn → lat-Latn). Tags already 639-3 (xtg, pgl,
      # sga, mga, xpi, non, und, cel) pass through.
      LANGUAGE_MAP = { "la" => "lat", "ga" => "gle", "gd" => "gla", "en" => "eng", "fr" => "fra" }.freeze

      # P61-3: known-truncation script subtags, normalized to their BCP-47
      # form. Keyed on EVIDENCE (RIIG's IND-01-01 carries seg
      # xml:lang="xtg-Lat" beside its own mainLang="xtg-Latn"; 8 live
      # passages measured) — a repair for a measured upstream defect, never
      # a blanket rewrite.
      SUBTAG_REPAIRS = { "Lat" => "Latn" }.freeze

      module_function

      # Map an upstream xml:lang tag to Nabu's ISO 639-3 form. nil-safe,
      # nil/empty → nil.
      def normalize_language(tag)
        return nil if tag.nil? || tag.empty?

        primary, rest = tag.split("-", 2)
        mapped = LANGUAGE_MAP.fetch(primary, primary)
        rest = SUBTAG_REPAIRS.fetch(rest, rest) if rest
        rest ? "#{mapped}-#{rest}" : mapped
      end

      # The kept child element of a +choice+ node (Nokogiri element), or nil
      # for an empty choice.
      def choice_branch(choice)
        elements = choice.element_children
        CHOICE_PREFERENCE.each do |name|
          found = elements.find { |element| element.name == name }
          return found if found
        end
        elements.first
      end

      # A <gap>'s annotation hash: reason/quantity/extent/unit attributes,
      # integers where numeric (the DdbdpParser shape).
      def gap_annotation(node)
        %w[reason quantity extent unit].each_with_object({}) do |attribute, gap|
          value = node[attribute]
          next if value.nil? || value.empty?

          gap[attribute] = value.match?(/\A\d+\z/) ? Integer(value, 10) : value
        end
      end

      # House line folding: whitespace runs collapse to one space, ends
      # strip, NFC (the P6-4 boundary; text_normalized is minted downstream
      # by Passage.new).
      def fold(text)
        Normalize.nfc(text.gsub(/[[:space:]]+/, " ").strip)
      end

      # Non-whitespace grapheme clusters — "letters restored", the number a
      # print edition's brackets would enclose.
      def grapheme_count(text)
        text.gsub(/[[:space:]]/, "").grapheme_clusters.size
      end

      # A folded line whose only content is gap markers is not citable text.
      def gap_only?(text)
        text.gsub(GAP_MARKER, "").gsub(/[[:space:]]/, "").empty?
      end

      # The lean leiden annotation hash for one accumulated line/state:
      # gaps list, supplied/unclear counts, cancellation flag — only
      # non-empty keys (honest sparsity).
      def leiden_annotations(gaps:, supplied:, unclear:, cancelled:)
        result = {}
        result["gaps"] = gaps unless gaps.empty?
        result["supplied_chars"] = supplied if supplied.positive?
        result["unclear_chars"] = unclear if unclear.positive?
        result["cancelled"] = true if cancelled
        result
      end
    end
  end
end
