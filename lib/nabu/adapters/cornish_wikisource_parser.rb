# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The cornish-wikisource parser family: ONE rendered page (api.php
    # action=parse, pinned to the page's revid) of the traditional Cornish
    # texts on Multilingual Wikisource → text lines, each carrying the
    # edition's own reference where the transcription prints one. The
    # pages are hand-keyed copies of 19th-century editions (Norris 1859,
    # Stokes 1862–1872) and later files, typed line by line with the
    # editions' furniture inline — line numbers after a tab, folio marks,
    # speaker rubrics, Latin stage directions, the editors' footnotes and
    # variant readings — so the parse is a line classifier driven by a
    # per-work Profile rather than markup.
    #
    # == Profile modes
    #
    # :verse   — numbered verse (the Ordinalia, the Creacon, Beunans
    #            Meriasek, the Charter Fragment): the edition prints every
    #            fifth (or every fourth) number after a tab, "[n]" on the
    #            Charter; every verse line gets its number — printed, or
    #            counted on from the last printed one (lines before the
    #            first printed number count back from it). A printed
    #            number that disagrees with the count wins and is tallied
    #            (Result#renumbered).
    # :stanza  — Pascon agan Arluth: a stanza number opens each stanza;
    #            lines carry stanza + line-in-stanza.
    # :entries — the Campanile-ordered Vocabularium: "form  latin  entry"
    #            columns; the Cornish form is the text, the Latin lemma and
    #            the glossary's entry number ride along.
    # :lines   — unnumbered verse or manuscript lines (one passage each).
    # :prose   — paragraphs (Tregear, Lhuyd, Bodinar); a paragraph over
    #            SPLIT_AT characters splits at sentence ends.
    #
    # == Furniture (every mode)
    #
    # Speaker rubrics (an all-capitals line: DEUS PATER, IHC., LUCYFER) set
    # the speaker of the lines after them and are not passages; capitals
    # lines the profile names as headings (HIC INCIPIT, the homily titles)
    # set the section. Folio marks ("57b.", "fo. 6 a.", a bare "12a" in
    # prose) set the folio. Stage directions (a wholly bracketed line, a
    # Latin rubric opening Hic/Tunc/Et …) are their own passages, kind
    # :stage. The editors' footnote blocks (Norris's "L. 1530. …", "·a
    # This stanza …") run to the next blank line and drop; inline variant
    # readings ({N …}, [425N], "* MS. …") leave the text and ride the
    # line's apparatus. Text is NFC; whitespace collapses.
    class CornishWikisourceParser
      Profile = Data.define(:mode, :start, :stop, :translation_from, :headings) do
        def initialize(mode:, start: nil, stop: nil, translation_from: nil, headings: nil)
          super
        end
      end

      Line = Data.define(:text, :kind, :line, :stanza, :entry, :gloss, :speaker, :folio, :section,
                         :stage, :apparatus) do
        def initialize(text:, kind:, line: nil, stanza: nil, entry: nil, gloss: nil, speaker: nil,
                       folio: nil, section: nil, stage: nil, apparatus: nil)
          super
        end
      end

      Result = Data.define(:lines, :renumbered)

      FURNITURE = [".wst-header", "#headertemplate", "#ws-data", ".ws-noexport", ".ws-pagenum",
                   ".mw-references-wrap", "sup.reference", ".catlinks", "style", "script", "link",
                   "img", "figure", ".mw-editsection", "#toc", ".toc"].freeze
      BLOCKS = %w[div table tbody tr td th ul ol li dl dd dt blockquote center section h1 h2 h3 h4 h5 h6].freeze

      NOTE_START = /\A(?:L+[.,]*\s*\d|L[.,]\s+\S|Lines?\s+\d|·?[a-z]\s?(?:This|These|The|MS\.?|Pryce|We|I|It|See)\b|
                      ·?[a-z]\s[A-Z][a-z]+\s[a-z]+\s(?:struck|written|added|omitted|erased)\b|
                      \{Note|\{Anglo|\{Tabs|\[The\sDrama|In\sthe\sabove\slist)/x
      SEPARATOR = /\A[-—–_=·\s]+\z/
      CAST_LIST = /\A[^\t]+\t[IVXLCl]+[s~]?\s*(?:\t|\z)/
      LEADING_FOLIO = /\A(\d{1,3}[ab])(?:\.\s*|\s+)/
      LEADING_JUNK = /\A\d+#\s*/
      FOLIO_MARK = /\s*\bfo\.\s*(\d{1,3}),?\s*([ab])\.?/
      PROSE_FOLIO = /\A(\d{1,3}[ab]?)\z/
      APPARATUS = [/\s+\d*In the MS\..*\z/, /\{[^{}]*\}?/, /\[\d+[A-Z,]+\]/, /\[sic\]/, /\t+\d+\s+MS\..*\z/,
                   /\s{3,}\*\s.*\z/, /\s+\*(?=\s|\z)/].freeze
      PRINTED_NUMBER = /(?:\t+|\s{2,})(\d{1,4})\s*\z/
      BRACKET_NUMBER = /\s*\[(\d{1,4})\]\s*\z/
      STANZA_NUMBER = /\A(\d{1,3})\s+(?=\S)/
      TRAILING_STAGE = /\s+\[([^\]\[]*)\z/
      LATIN_RUBRIC = /\A(?:hic|nunc|tunc|tune|et|ad|modo|deinde|postea|iterum|cantant|heare\sendeth|here\sendeth|
                        quo\sfacto|finis|explicit)\b/xi
      # The Latin stage verbs of the Ordinalia and Beunans Meriasek rubrics
      # (an unnumbered line carrying one is a direction, not verse).
      STAGE_VERB = /\b(?:dicit|dicens|dicat|dicunt|ueniet|veniet|uenit|venit|ueniat|veniat|ueniant|veniant|
                     descendit|descendat|ascendit|ascendat|pompabit|transeat|tranceat|exeat|intret|
                     vadit|vadat|faciat|ludit|recedat|accedat|surgat|portet|ponat|capiat|accipiat|eant)\b/xi
      # An ordinal before a speaker (Is PUER, IIIs TORTOR) and a footnote
      # letter after one (UXOR EJUS c) are part of the rubric.
      SPEAKER_ORDINAL = /\A[IVXivx1l]+s\.?\s+/
      SPEAKER_NOTE = /\s+[a-z*]\z/
      SPLIT_AT = 1_500

      def parse(html, profile)
        @renumbered = []
        lines = raw_lines(html)
        lines = window(lines, profile)
        items = classify(lines, profile)
        items = number_verse(items) if profile.mode == :verse
        Result.new(lines: items, renumbered: @renumbered)
      end

      # The rendered page → raw text lines, tabs kept (the editions' line
      # numbers sit after them): <br> and block ends break lines, a
      # paragraph end leaves a blank line, <pre> keeps its own newlines.
      def raw_lines(html)
        root = Nokogiri::HTML5.fragment(html.to_s)
        root.css(FURNITURE.join(", ")).each(&:remove)
        buffer = +""
        walk(root, buffer, pre: false)
        buffer.split("\n", -1).map { |line| line.tr(" ", " ").sub(/[ \r]+\z/, "") }
      end

      private

      def walk(node, buffer, pre:)
        node.children.each do |child|
          if child.text?
            buffer << (pre ? child.text : child.text.tr("\n", " "))
          elsif child.element?
            name = child.name
            if name == "br"
              buffer << "\n"
            elsif name == "pre"
              buffer << "\n"
              walk(child, buffer, pre: true)
              buffer << "\n\n"
            elsif name == "p"
              walk(child, buffer, pre: pre)
              buffer << "\n\n"
            elsif BLOCKS.include?(name)
              buffer << "\n"
              walk(child, buffer, pre: pre)
              buffer << "\n"
            else
              walk(child, buffer, pre: pre)
            end
          end
        end
      end

      # The profile's start/stop window: from the first line matching
      # +start+ (inclusive) to the first matching +stop+ (exclusive).
      def window(lines, profile)
        if profile.start
          first = lines.index { |line| line.strip.match?(profile.start) }
          lines = first ? lines.drop(first) : []
        end
        if profile.stop
          last = lines.index { |line| line.strip.match?(profile.stop) }
          lines = lines.take(last) if last
        end
        lines
      end

      def classify(lines, profile)
        state = { speaker: nil, folio: nil, section: nil, stanza: nil, in_stanza: 0, note: false,
                  translation: false }
        lines.each_with_object([]) do |raw, out|
          if raw.strip.empty?
            state[:note] = false
            next
          end
          state[:translation] = true if profile.translation_from && raw.strip.match?(profile.translation_from)
          next if skip_line?(raw, state, profile)

          case profile.mode
          when :entries then entry_line(raw, out)
          when :prose then prose_line(raw, state, profile, out)
          else verse_line(raw, state, profile, out)
          end
        end
      end

      def skip_line?(raw, state, profile)
        line = raw.strip
        return true if state[:note]
        return true if line.match?(SEPARATOR)
        return true if profile.mode != :entries && line.match?(CAST_LIST)

        if profile.mode != :entries && line.match?(NOTE_START)
          state[:note] = true
          return true
        end
        false
      end

      # -- :entries ------------------------------------------------------------

      def entry_line(raw, out)
        columns = raw.strip.split(/\s{2,}/)
        return if columns.size < 2

        entry = columns.last.match?(/\A\d+\z/) ? columns.pop : fused_entry!(columns)
        form = clean(columns.shift)
        gloss = clean(columns.join(" "))
        return unless form.match?(/\p{L}/)

        out << Line.new(text: form, kind: :entry, entry: entry, gloss: gloss.empty? ? nil : gloss)
      end

      # A long Latin column leaves one space, or none, before the entry
      # number ("idromellum l. mulsum 866", "ancilla l. abra l. serua196",
      # 23 lines of the full list): the trailing digits of the Latin column
      # are the number. The form column alone never yields one.
      def fused_entry!(columns)
        return nil if columns.size < 2

        latin, number = columns.last.match(/\A(.*\D)\s*(\d+)\z/)&.captures
        return nil unless number

        columns[-1] = latin
        number
      end

      # -- :prose --------------------------------------------------------------

      def prose_line(raw, state, profile, out)
        line = clean(raw)
        if (folio = line[PROSE_FOLIO, 1])
          state[:folio] = folio
          return
        end
        if heading?(line, profile) || (line.match?(/\A\[[^\]]*\]\z/) && line.match?(/\A\[[[:upper:]\d ]+\]\z/))
          state[:section] = line.delete_prefix("[").delete_suffix("]")
          return
        end
        return unless line.match?(/\p{L}/)

        kind = state[:translation] ? :translation : :prose
        split_paragraph(line).each do |text|
          out << Line.new(text: text, kind: kind, folio: state[:folio], section: state[:section])
        end
      end

      def split_paragraph(text)
        return [text] if text.length <= SPLIT_AT

        text.split(/(?<=[.?!])\s+/).each_with_object([+""]) do |sentence, chunks|
          chunks << +"" if !chunks.last.empty? && chunks.last.length + sentence.length > SPLIT_AT
          chunks.last << (chunks.last.empty? ? sentence : " #{sentence}")
        end.reject(&:empty?)
      end

      # -- :verse / :stanza / :lines -------------------------------------------

      def verse_line(raw, state, profile, out)
        line = raw.sub(LEADING_JUNK, "")
        if (match = line.strip.match(LEADING_FOLIO))
          state[:folio] = match[1]
          line = line.strip.delete_prefix(match[0])
        end
        if (match = line.match(FOLIO_MARK))
          state[:folio] = "#{match[1]}#{match[2]}"
          line = line.sub(FOLIO_MARK, "")
        end
        apparatus = []
        APPARATUS.each do |pattern|
          line = line.gsub(pattern) do |found|
            apparatus << found.strip.delete_prefix("*").strip
            " "
          end
        end
        apparatus.reject!(&:empty?)
        printed = nil
        if (profile.mode == :verse) && (match = line.match(BRACKET_NUMBER) || line.match(PRINTED_NUMBER))
          printed = Integer(match[1], 10)
          line = line[0...match.begin(0)]
        end
        stage = nil
        if (match = line.match(TRAILING_STAGE)) && line[0...match.begin(0)].match?(/\p{L}/)
          stage = clean(match[1])
          line = line[0...match.begin(0)]
        end
        text = clean(line)
        return unless text.match?(/\p{L}/)

        if heading?(text, profile) && speaker_rubric?(text)
          state[:section] = text.delete_suffix(".").strip
          return
        end
        if stage_direction?(text, printed, profile)
          out << Line.new(text: text.delete_prefix("[").delete_suffix("]").strip, kind: :stage,
                          speaker: state[:speaker], folio: state[:folio], section: state[:section])
          return
        end
        if speaker_rubric?(text)
          state[:speaker] = speaker_name(text)
          if (direction = text[/\[([^\]]*)\]?\z/, 1])
            out << Line.new(text: clean(direction), kind: :stage, speaker: state[:speaker],
                            folio: state[:folio], section: state[:section])
          end
          return
        end

        stanza = nil
        in_stanza = nil
        if profile.mode == :stanza
          if (match = text.match(STANZA_NUMBER))
            state[:stanza] = match[1]
            state[:in_stanza] = 0
            text = text.delete_prefix(match[0])
          end
          state[:in_stanza] += 1
          stanza = state[:stanza]
          in_stanza = state[:in_stanza]
        end
        kind = state[:translation] ? :translation : :verse
        out << Line.new(text: text, kind: kind, line: printed || in_stanza, stanza: stanza,
                        speaker: state[:speaker], folio: state[:folio], section: state[:section],
                        stage: stage, apparatus: apparatus.empty? ? nil : apparatus.join(" · "))
      end

      def stage_direction?(text, printed, profile)
        return false if profile.mode == :lines
        return true if text.match?(/\A\[.*\]?\z/)

        printed.nil? && (text.match?(LATIN_RUBRIC) || text.match?(STAGE_VERB))
      end

      def speaker_rubric?(text)
        bare = speaker_name(text).sub(SPEAKER_ORDINAL, "").gsub(".i.", "")
        bare.scan(/[[:upper:]]/).size >= 2 && !bare.match?(/[a-z]/) && bare.length <= 48
      end

      # The rubric as the speaker's name: bracketed direction and footnote
      # letter off, a leading stray (·, "49.") off, the ordinal kept ("1s"
      # read "Is").
      def speaker_name(text)
        text.sub(/\s*\[.*\z/, "").sub(SPEAKER_NOTE, "").sub(/\A[·\s]+|\A\d+\.\s*/, "")
            .sub(/\A1(?=[sS]\b)/, "I").delete_suffix(".").strip
      end

      def heading?(text, profile)
        return false unless profile.headings

        text.match?(profile.headings)
      end

      # Verse numbering: printed numbers are anchors. An anchor no
      # neighbouring anchor agrees with (the line count between them
      # matches neither the previous nor the next printed number) is a
      # misprint of the transcription ("1400" between 1455 and 1465) and is
      # ignored; the agreed anchors number the lines between them by
      # counting on, the lines before the first by counting back. A jump
      # between agreed anchors (a resync) is tallied in Result#renumbered.
      def number_verse(items)
        verse = items.each_index.select { |index| items[index].kind == :verse }
        printed = verse.each_with_index.filter_map do |index, position|
          [position, items[index].line] if items[index].line
        end
        anchors = printed.each_with_index.select do |(position, number), at|
          (agrees?(printed[at - 1], position, number) && at.positive?) ||
            agrees?(printed[at + 1], position, number)
        end.to_h(&:first)
        return items if anchors.empty?

        numbers = number_positions(verse.size, anchors)
        items.each_with_index.map do |item, index|
          next item unless item.kind == :verse

          number = numbers[verse.index(index)]
          item.with(line: number&.positive? ? number : nil)
        end
      end

      def agrees?(other, position, number)
        return false unless other

        other_position, other_number = other
        other_number - number == other_position - position
      end

      def number_positions(count, anchors)
        first_position, first_number = anchors.first
        numbers = Array.new(count)
        (0...first_position).each { |position| numbers[position] = first_number - (first_position - position) }
        current = nil
        (first_position...count).each do |position|
          if (number = anchors[position])
            @renumbered << [current + 1, number] if current && number != current + 1
            current = number
          else
            current += 1
          end
          numbers[position] = current
        end
        numbers
      end

      def clean(text)
        Nabu::Normalize.nfc(text.to_s.gsub(/[[:space:]]+/, " ").strip)
      end
    end
  end
end
