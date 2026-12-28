# frozen_string_literal: true

module Nabu
  module Adapters
    # Odia verse as the Odia Wikisource keys it: the passage is the verse
    # (a couplet, a stanza) the page itself closes with its danda marks.
    #
    # == The rule (per page)
    #
    # The page's strongest mark is its close (the strongest that closes at
    # least a tenth of its marked lines): a verse number after a danda
    # (Sāraḷā's "…ସର୍ବକାର୍ଯ୍ୟ ।୧ ।", the Bhāgabata's "… ॥ ୦୧", the cautiśā's
    # "।। ୦୧ ।।", Sāraḷā's section ends "।୧୫୬-୭୦୩୯ ।" — the verse and the
    # running total) or a bare number in brackets ("…(୧)"); else a double
    # danda (॥, or two single dandas "।।" as many pages key it — the
    # Jagamohana Rāmāyaṇa's one-line couplets, the songs' two-line
    # stanzas); else a single danda (the Harivaṃśa's couplets: the first
    # half bare, the second closed "।"). Lines before a close join its
    # verse. A stanza break (a blank line) ends an open verse too — save a
    # verse left open on a half-line (ending in a single danda or a comma)
    # on a page closed by numbers or double dandas: there the blank line
    # only parts the couplet's halves (the cautiśā scans' keying), and the
    # verse runs on. A page that marks nothing keeps each stanza whole.
    #
    # == The edition's apparatus (only where a work carries one)
    #
    # The Sāraḷā Mahābhārata page is keyed from a critical edition that
    # sets its variant readings and glosses between the verses: a rule of
    # dashes, then notes keyed to a verse and half-line ("୧୨/୨ …",
    # "୪୧ ।୨ …", "୨୯ ପଦପରେ … ଅଧିକା ପାଠ" — every note opens with a
    # numeral, no verse line does). An apparatus block opens at such a rule
    # or note line and runs while the lines are note lines or end in a
    # bare danda (the notes' own sentences); the first other line is the
    # text again — save after a note announcing an added reading
    # ("… ଅଧିକା ପାଠ -"), whose added lines run through the next bare
    # danda. The apparatus never reaches a passage: its lines are counted,
    # never kept.
    module OdiaVerse
      ODIA_DIGIT = "[୦-୯0-9]"
      # the number may carry the edition's bracketed tag after it ("।୫ । (କପିଳେନ୍ଦ୍ର)")
      VERSE_NUMBER = /(?:[।॥]\s*#{ODIA_DIGIT}[୦-୯0-9\-–]*\s*[।॥]*|\(\s*#{ODIA_DIGIT}+\s*\))\s*(?:\([^()]*\)\s*)*\z/o
      DOUBLE_DANDA = /(?:॥|।\s*।)\s*\z/
      BARE_DANDA = /।\s*\z/
      MARKS = [VERSE_NUMBER, DOUBLE_DANDA, BARE_DANDA].freeze
      # a couplet's first half, left open: a single danda (not the second of
      # a pair) or a comma
      OPEN_HALF = /(?:(?<![।॥\s])\s*।|,)\s*\z/
      NOTE_LINE = /\A#{ODIA_DIGIT}/o
      RULE_LINE = /\A[-–—_]{3,}\s*\z/
      # the rule as a reader re-inserts it where the rendering drew an <hr>
      RULE_MARK = "-----"
      # a note announcing an added reading ("୨୯ ପଦପରେ କେତେକ ପୋଥିରେ ଅଧିକା ପାଠ -"):
      # the added lines are apparatus through the next bare danda
      ADDED_READING = /(?:ପାଠ|-)\s*\z/

      # +verses+ — [text, tag] pairs (tag: the stanza tag the verse opened
      # in); +apparatus_lines+ — the edition's note lines left out.
      Split = Data.define(:verses, :apparatus_lines)

      module_function

      # +stanzas+ — [lines, tag] pairs in page order → Split.
      def page(stanzas, apparatus: false)
        dropped = 0
        kept = stanzas.map do |lines, tag|
          next [lines, tag] unless apparatus

          lines, count = strip_apparatus(lines)
          dropped += count
          [lines, tag]
        end
        Split.new(verses: verses(kept), apparatus_lines: dropped)
      end

      def verses(stanzas)
        close = close_mark(stanzas.flat_map(&:first))
        carry = close && close != BARE_DANDA
        out = []
        pending = []
        tag = nil
        stanzas.each do |lines, stanza_tag|
          lines.each do |line|
            tag = stanza_tag if pending.empty?
            pending << line
            next unless close && line.match?(close)

            out << [pending.join("\n"), tag]
            pending = []
          end
          next if pending.empty? || (carry && pending.last.match?(OPEN_HALF))

          out << [pending.join("\n"), tag]
          pending = []
        end
        out << [pending.join("\n"), tag] unless pending.empty?
        out
      end

      # The strongest mark that closes at least a tenth of the page's
      # marked lines (each line counted under its strongest mark): a few
      # numbered lines in a page of single-danda couplets do not make it a
      # numbered page.
      def close_mark(lines)
        counts = Hash.new(0)
        lines.each do |line|
          mark = MARKS.find { |candidate| line.match?(candidate) }
          counts[mark] += 1 if mark
        end
        total = counts.values.sum
        MARKS.find { |mark| counts[mark].positive? && counts[mark] * 10 >= total }
      end

      def strip_apparatus(lines)
        kept = []
        dropped = 0
        inside = false
        added = false
        lines.each do |line|
          if line.match?(RULE_LINE) || line.match?(NOTE_LINE)
            inside = true
            added = line.match?(NOTE_LINE) && line.match?(ADDED_READING)
          elsif added
            added = !line.match?(BARE_DANDA)
          elsif !(inside && line.match?(BARE_DANDA) && !line.match?(VERSE_NUMBER))
            inside = false
          end
          inside ? dropped += 1 : kept << line
        end
        [kept, dropped]
      end
    end
  end
end
