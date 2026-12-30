# frozen_string_literal: true

require "date"
require_relative "watch_list_check"

module Nabu
  module Ops
    # `rake boards:check` — the GitHub watch list is swept when a phase
    # opens: the newest "checked" date of its rows (WatchListCheck's
    # "## GH watch list" section) may be no older than the open phase's
    # adoption date. When it is, no sweep has run since the phase opened,
    # and the check names every watched row checked before the adoption
    # (a row whose state opens CLOSED or DORMANT is retired and not named).
    #
    # The open phase: `phase=N` in the boards' loop-state file, else the
    # highest-numbered p<N>-plan.md. Its plan doc's first line carries the
    # adoption ("# PN "…" — ADOPTED 2026-12-30T06:29:28Z, running.") while
    # the phase runs and "CLOSED <date>: …" once it has merged; a closed
    # phase is no open phase, and the check skips, saying so — as it does
    # with no boards dir, no plan doc, a header naming no adoption, or no
    # watch list (a public clone, a lane worktree). Date arithmetic over
    # gitignored files only — never the network.
    class WatchSweepCheck
      LOOP_STATE = "loop-state"
      PLAN = /\Ap(\d+)-plan\.md\z/
      ADOPTED = /\bADOPTED\s+(\d{4}-\d{2}-\d{2})/
      CLOSED = /\bCLOSED\b/

      Report = Data.define(:skipped, :reason, :phase, :adopted, :newest, :findings) do
        def clean? = findings.empty?
      end

      def initialize(boards_dir:)
        @dir = boards_dir
      end

      def run
        return skip("no boards at #{@dir}") unless File.directory?(@dir)

        number = phase_number or return skip("no phase plan doc on the boards")
        adopted = adoption(number)
        return adopted if adopted.is_a?(Report)

        rows = WatchListCheck.new(boards_dir: @dir).rows
        return skip("no GH watch list rows on the boards", phase: number) if rows.empty?

        judge(number, adopted, rows)
      end

      private

      def judge(number, adopted, rows)
        newest = rows.filter_map(&:checked).max
        report = { skipped: false, reason: nil, phase: number, adopted: adopted, newest: newest }
        return Report.new(**report, findings: []) if newest && newest >= adopted

        stale = rows.reject(&:retired?).select { |row| row.checked.nil? || row.checked < adopted }
        head = "the newest checked date #{newest&.iso8601 || '(none readable)'} is older than P#{number}'s " \
               "adoption #{adopted.iso8601}: no sweep of the GH watch list since the phase opened"
        Report.new(**report, findings: [head] + stale.map { |row| stale_line(row) })
      end

      def stale_line(row)
        checked = row.checked ? "checked #{row.checked.iso8601}" : "no readable checked date"
        "#{row.file}: #{row.id} · #{row.thread} — #{checked}, before the adoption; re-sweep the thread"
      end

      # The loop state's phase, else the highest plan doc's number.
      def phase_number
        state = File.join(@dir, LOOP_STATE)
        if File.file?(state)
          number = File.read(state, encoding: Encoding::UTF_8)[/^phase=(\d+)\s*$/, 1]
          return number.to_i if number
        end
        Dir.children(@dir).filter_map { |entry| entry[PLAN, 1]&.to_i }.max
      end

      # The adoption date of phase +number+, or a skip Report saying why
      # there is none.
      def adoption(number)
        path = File.join(@dir, "p#{number}-plan.md")
        return skip("no plan doc for P#{number}", phase: number) unless File.file?(path)

        header = File.foreach(path, encoding: Encoding::UTF_8).first.to_s
        date = header[ADOPTED, 1]
        return Date.iso8601(date) if date
        return skip("P#{number} is closed: no open phase", phase: number) if header.match?(CLOSED)

        skip("P#{number}'s plan header names no adoption date", phase: number)
      rescue Date::Error
        skip("P#{number}'s plan header carries an unreadable adoption date", phase: number)
      end

      def skip(reason, phase: nil)
        Report.new(skipped: true, reason: reason, phase: phase, adopted: nil, newest: nil, findings: [])
      end
    end
  end
end
