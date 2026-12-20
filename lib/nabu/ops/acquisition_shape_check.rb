# frozen_string_literal: true

require "date"

module Nabu
  module Ops
    # The acquisition board's shape, half of `rake boards:check` (owner
    # rulings of 2026-12-20). Two probes over acquisition/plan.md, both
    # LOCAL (the board is instance state — a public clone or a lane
    # worktree skips cleanly):
    #
    # 1. SEGMENT SHAPE — every "## P<N> segment (<date>)" section dated on
    #    or after the ruling opens with its tables (the coverage table
    #    against the outside list and the catalogue read by language) and
    #    closes by naming the next basket. A section must carry the two
    #    part labels "Opening tables" and "Closing basket" (as a heading,
    #    a bold label or a plain "Label:" line); a section missing either
    #    is a finding, named. Sections dated before the ruling are history.
    #
    # 2. LADDER COLUMNS — the coverage-goals ladder (the first "## "
    #    heading naming a ladder) shows, for every candidate, its share of
    #    text from before 1500 and its text quality. A ladder written as a
    #    table needs both columns, filled on every row ("not known" is an
    #    answer; an empty cell is not); a ladder written as numbered rungs
    #    needs both labels on every rung. A ladder whose heading is dated
    #    before the ruling is not checked: one NOTE line says so until the
    #    next re-rank.
    class AcquisitionShapeCheck
      PLAN = File.join("acquisition", "plan.md")
      RULING = Date.new(2026, 12, 20)
      DATE = /(\d{4}-\d{2}-\d{2})/
      SECTION = /\A## /
      SEGMENT_HEADING = /\A## (P\d+[a-z]?) segment\b/
      LADDER_HEADING = /\A## .*\bladder\b/i
      OPENING = /opening tables?/i
      CLOSING = /closing basket/i
      PERIOD = /share before 1500/i
      QUALITY = /text quality/i
      RUNG = /\A\s*(\d+)\.\s+(.*)/

      Report = Data.define(:skipped, :findings, :notes) do
        def clean? = findings.empty?
      end

      def initialize(boards_dir:)
        @boards_dir = boards_dir
      end

      def run
        path = File.join(@boards_dir, PLAN)
        return Report.new(skipped: true, findings: [], notes: []) unless File.file?(path)

        sections = split(File.readlines(path, chomp: true, encoding: Encoding::UTF_8))
        notes = []
        findings = segment_findings(sections) + ladder_findings(sections, notes)
        Report.new(skipped: false, findings: findings, notes: notes)
      end

      private

      # [[heading, body lines]] for every "## " section.
      def split(lines)
        lines.each_with_object([]) do |line, sections|
          if line.match?(SECTION)
            sections << [line, []]
          elsif sections.any?
            sections.last.last << line
          end
        end
      end

      def dated(heading)
        stamp = heading[DATE, 1]
        stamp && Date.iso8601(stamp)
      rescue Date::Error
        nil
      end

      def segment_findings(sections)
        sections.flat_map do |heading, body|
          name = heading[SEGMENT_HEADING, 1] or next []
          date = dated(heading)
          next [] unless date && date >= RULING

          text = body.join("\n")
          missing = []
          missing << "the opening tables" unless text.match?(OPENING)
          missing << "the closing basket" unless text.match?(CLOSING)
          missing.map do |part|
            "acquisition/plan.md: #{name} segment (#{date}) lacks #{part} " \
              "(a segment opens with the coverage table and the catalogue read by language, " \
              "and closes by naming the next basket)"
          end
        end
      end

      def ladder_findings(sections, notes)
        heading, body = sections.find { |head, _| head.match?(LADDER_HEADING) }
        return [] unless heading

        date = dated(heading)
        unless date && date >= RULING
          notes << "the acquisition ladder (#{date || 'undated'}) was ranked before the ruling of " \
                   "#{RULING} — its rows gain the share-before-1500 and text-quality columns at the next re-rank"
          return []
        end

        table = body.drop_while { |line| !line.start_with?("|") }.take_while { |line| line.start_with?("|") }
        table.size >= 2 ? table_findings(table) : rung_findings(body)
      end

      def cells(line) = line.strip.delete_prefix("|").delete_suffix("|").split("|", -1).map(&:strip)

      def table_findings(table)
        header = cells(table.first)
        period = header.index { |cell| cell.match?(PERIOD) }
        quality = header.index { |cell| cell.match?(QUALITY) }
        unless period && quality
          return ["acquisition/plan.md: the ladder table lacks the columns \"share before 1500\" and " \
                  "\"text quality\" (every candidate carries both)"]
        end

        table.drop(2).filter_map do |line|
          row = cells(line)
          empty = []
          empty << "share before 1500" if row[period].to_s.empty?
          empty << "text quality" if row[quality].to_s.empty?
          next if empty.empty?

          "acquisition/plan.md: ladder row #{row.first.to_s.delete('*')} has no #{empty.join(' and no ')} " \
            "(\"not known\" is an answer; an empty cell is not)"
        end
      end

      def rung_findings(body)
        body.filter_map do |line|
          match = line.match(RUNG) or next
          missing = []
          missing << "share before 1500" unless line.match?(PERIOD)
          missing << "text quality" unless line.match?(QUALITY)
          next if missing.empty?

          title = match[2][/\*\*(.+?)\*\*/, 1] || match[2][0, 60]
          "acquisition/plan.md: ladder rung #{match[1]} (#{title}) names no #{missing.join(' and no ')}"
        end
      end
    end
  end
end
