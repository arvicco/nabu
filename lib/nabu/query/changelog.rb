# frozen_string_literal: true

require "date"
require "time"

require_relative "../store/run_findings"

module Nabu
  module Query
    # `nabu changelog`: what the history ledger recorded of a source's
    # syncs — the counts on each runs row and, under them, the run's
    # findings (ledger run_findings: quarantined files with their error,
    # withdrawn documents with their reason, collisions, stages held or
    # deferred). Read from the LEDGER only: it is permanent (local/), so a
    # past run's findings outlive every rebuild; the catalogue's provenance
    # journal holds the same quarantines but is derived and dropped at a
    # rebuild, and is never read here.
    #
    # Lines only (no Thor): the command prints them. Dates only — no time
    # of day ever reaches the reader.
    class Changelog
      SYNC = "sync"
      SUCCEEDED = "succeeded"
      # const: how far back from the newest batch row its siblings may have
      # started (a whole `sync --all` runs in one process; a pid the system
      # hands out again days later is another batch)
      BATCH_WINDOW_SECONDS = 48 * 3600
      COLUMNS = %i[id source_slug status started_at finished_at added updated withdrawn_count errored notes].freeze

      def initialize(ledger)
        @ledger = ledger
      end

      def runs? = !@ledger.nil? && @ledger.table_exists?(:runs)

      # The successful syncs of +slug+, newest first.
      def succeeded(slug)
        return [] unless runs?

        sync_runs.where(source_slug: slug, status: SUCCEEDED).exclude(finished_at: nil)
                 .order(Sequel.desc(:finished_at), Sequel.desc(:id)).select(*COLUMNS).all
      end

      # The newest sync row of +slug+, whatever its status.
      def latest(slug)
        return nil unless runs?

        sync_runs.where(source_slug: slug).order(Sequel.desc(:id)).select(*COLUMNS).first
      end

      # One sync row by id (nil when absent or not a sync).
      def run(id)
        return nil unless runs?

        sync_runs.where(id: Integer(id)).select(*COLUMNS).first
      end

      # The newest batch: every sync row sharing the pid of the newest sync
      # row that carries one, started inside BATCH_WINDOW_SECONDS before it
      # — failures first, then the sources with findings, then the rest
      # (run order within each). Empty when no row carries a pid.
      def batch
        return [] unless runs? && @ledger[:runs].columns.include?(:pid)

        newest = sync_runs.exclude(pid: nil).order(Sequel.desc(:id)).select(:pid, :started_at).first
        return [] if newest.nil?

        floor = time(newest[:started_at]) - BATCH_WINDOW_SECONDS
        rows = sync_runs.where(pid: newest[:pid]).order(:id).select(*COLUMNS).all
                        .select { |row| time(row[:started_at]) >= floor }
        rows.sort_by.with_index { |row, index| [batch_rank(row), index] }
      end

      def findings(row) = Store::RunFindings.for_run(@ledger, row[:id])

      # The counts line of one run row.
      def counts_line(row)
        "#{date(row[:finished_at] || row[:started_at])}  +#{row[:added].to_i} added  " \
          "~#{row[:updated].to_i} revised  -#{row[:withdrawn_count].to_i} withdrawn"
      end

      # A run that did not succeed, in one line (status and its notes).
      def failure_line(row)
        notes = Store::RunFindings.truncate(row[:notes])
        "#{date(row[:started_at])}  #{row[:status].to_s.upcase}#{" — #{notes}" if notes}"
      end

      # The run's findings as indented lines; a run with none says so.
      def finding_lines(row, indent:)
        list = findings(row)
        return ["#{indent}no findings recorded"] if list.empty?

        Store::RunFindings.lines(list, indent: indent)
      end

      def date(value)
        return "????-??-??" if value.nil?

        time(value).to_date.iso8601
      end

      private

      def sync_runs = @ledger[:runs].where(kind: SYNC)

      def time(value) = value.is_a?(Time) ? value : Time.parse(value.to_s)

      def batch_rank(row)
        return 0 unless row[:status] == SUCCEEDED

        failing = findings(row)
        (Store::RunFindings::KINDS - ["withdrawn"]).any? { |kind| failing.count(kind).positive? } ? 1 : 2
      end
    end
  end
end
