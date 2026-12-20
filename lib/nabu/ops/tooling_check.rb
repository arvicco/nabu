# frozen_string_literal: true

require "date"
require_relative "acquisition_check"

module Nabu
  module Ops
    # The tooling segment's half of `rake boards:check`, on the pattern of
    # the acquisition/outreach duty probes (AcquisitionCheck). LOCAL boards
    # only: no `.docs/tooling/` directory (a public clone, a lane worktree)
    # skips cleanly. Two probes:
    #
    # 1. SEGMENT PRESENCE — the CURRENT phase plan doc (the highest
    #    p<N>-plan.md), when N divides by three, must name a tooling packet
    #    ("tooling segment", "tooling packet", or a row title beginning
    #    "Tooling:") or state in one line why it carries none ("carries no
    #    tooling …"). A silent empty flags.
    #
    # 2. TALLY STAMP — the newest CLOSED gate (the highest-numbered phase
    #    row of the phase register with a merge stamp on its Time line)
    #    must have left a row in the tooling board's scenario-tally table
    #    (tooling/plan.md, the "Scenario tally" section; rows begin
    #    "| YYYY-MM-DD |"): a row dated on or after the PREVIOUS phase's
    #    merge — the window the closed phase ran in — or one whose gate cell
    #    names the closed phase. Fewer than two merged phase rows: too young
    #    a register to judge, the probe skips.
    class ToolingCheck
      DIR = "tooling"
      BOARD = File.join(DIR, "plan.md")
      PLAN = AcquisitionCheck::PLAN
      PACKET = /tooling (?:segment|packet)|\bTooling:/i
      JUSTIFIED = /carries no tooling/i
      TALLY_HEADING = /\A#+ .*scenario tally/i
      TALLY_ROW = /\A\|\s*(\d{4}-\d{2}-\d{2})\s*\|([^|]*)\|/
      PHASE_HEADER = /^## P(\d+)\b/

      Report = Data.define(:skipped, :findings) do
        def clean? = findings.empty?
      end

      def initialize(boards_dir:)
        @boards_dir = boards_dir
      end

      def run
        return Report.new(skipped: true, findings: []) unless File.directory?(File.join(@boards_dir, DIR))

        Report.new(skipped: false, findings: segment_findings + tally_findings)
      end

      private

      def segment_findings
        name, number = current_plan
        return [] unless name && (number % 3).zero?

        text = File.read(File.join(@boards_dir, name), encoding: Encoding::UTF_8)
        return [] if text.match?(PACKET) || text.match?(JUSTIFIED)

        ["#{name}: P#{number} divides by three but the plan doc names no tooling packet " \
         "and no carries-no-tooling reason (the tooling segment duty)"]
      end

      def current_plan
        return nil unless File.directory?(@boards_dir)

        plans = Dir.children(@boards_dir).sort.filter_map do |entry|
          match = entry.match(PLAN)
          [entry, match[1].to_i] if match
        end
        plans.max_by { |(_, number)| number }
      end

      def tally_findings
        closed, previous = merged_phases.first(2)
        return [] unless previous

        path = File.join(@boards_dir, BOARD)
        return ["#{BOARD} is absent (the tooling board carries the scenario tally)"] unless File.file?(path)

        rows = tally_rows(path)
        return ["#{BOARD}: no scenario tally section (a \"Scenario tally\" heading with its table)"] if rows.nil?

        number, = closed
        _, since = previous
        return [] if rows.any? { |date, gate| date >= since || gate.match?(/\bP#{number}\b/) }

        ["#{BOARD}: no scenario tally for the closed gate of P#{number} — no row dated on or after " \
         "#{since.iso8601} (the previous phase's merge) and none naming P#{number} " \
         "(rake scenarios:run at the gate, its board row stamped)"]
      end

      # [[number, merge date]] for the phase rows carrying a merge stamp on
      # their Time line, highest number first.
      def merged_phases
        path = File.join(@boards_dir, "phase-register.md")
        return [] unless File.file?(path)

        text = File.read(path, encoding: Encoding::UTF_8)
        numbers = text.scan(PHASE_HEADER).flatten.map(&:to_i)
        bodies = text.split(AcquisitionCheck::PHASE_ROW).drop(1)
        merged = numbers.zip(bodies).filter_map do |number, body|
          time_line = body.to_s.lines.find { |line| line.start_with?(AcquisitionCheck::TIME_LINE) }
          stamp = time_line&.match(AcquisitionCheck::MERGED)
          [number, Date.parse(stamp[1])] if stamp
        end
        merged.sort_by { |(number, _)| -number }
      end

      # [[date, gate cell]] from the tally section's table; nil when the
      # section is absent.
      def tally_rows(path)
        lines = File.readlines(path, chomp: true, encoding: Encoding::UTF_8)
        start = lines.index { |line| line.match?(TALLY_HEADING) }
        return nil unless start

        section = lines[(start + 1)..].take_while { |line| !line.match?(/\A#+ /) }
        section.filter_map do |line|
          match = line.match(TALLY_ROW)
          [Date.parse(match[1]), match[2].strip] if match
        end
      end
    end
  end
end
