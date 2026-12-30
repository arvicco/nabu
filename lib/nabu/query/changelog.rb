# frozen_string_literal: true

require "date"
require "time"

require_relative "../store/run_findings"

module Nabu
  module Query
    # `nabu changelog`: what the history ledger recorded of a source's
    # syncs and rebuild replays — the counts on each runs row and, under them, the run's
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
      # A rebuild's replay of a source: listed beside the syncs as a
      # re-reading, not a change, with what it set aside under it.
      REPLAY = "rebuild"
      SUCCEEDED = "succeeded"
      # const: how far back from the newest batch row its siblings may have
      # started (a whole `sync --all` runs in one process; a pid the system
      # hands out again days later is another batch)
      BATCH_WINDOW_SECONDS = 48 * 3600
      COLUMNS = %i[id source_slug kind status started_at finished_at added updated withdrawn_count errored
                   notes].freeze

      FAILED = "failed"
      # const: the run-card kinds whose runs sync a source (a load runs its
      # sync) — the gateway's own closed vocabulary, not a count of holdings.
      SYNC_CARD_KINDS = %w[load sync].freeze
      # const: seconds of clock slack when a run row is matched to the
      # card that ran it (the row is stamped inside the card's run)
      CARD_SLACK_SECONDS = 60
      # const: bytes read from the end of a run log for its error line
      LOG_TAIL_BYTES = 256 * 1024
      # Ruby's line for an error nothing rescued: "...: MESSAGE (Class)".
      ERROR_LINE = /: (?<message>.*) \((?<class>[A-Z][\w:]*)\)\s*\z/
      NO_CARD_LINE = "failed — no run log covers this run, so its class is not on record " \
                     "(a sync typed at a terminal printed its error there)"

      # +cards+: a callable returning the run cards (Ops::RunCards#all —
      # read only when a failed run is shown); none by default.
      def initialize(ledger, cards: -> { [] })
        @ledger = ledger
        @cards = cards
      end

      def runs? = !@ledger.nil? && @ledger.table_exists?(:runs)

      # The successful syncs of +slug+ and the rebuild replays of it, newest
      # first (#replay? tells them apart).
      def succeeded(slug)
        return [] unless runs?

        listed_runs.where(source_slug: slug, status: SUCCEEDED).exclude(finished_at: nil)
                   .order(Sequel.desc(:finished_at), Sequel.desc(:id)).select(*COLUMNS).all
      end

      def replay?(row) = row[:kind] == REPLAY

      # The newest sync row of +slug+, whatever its status.
      def latest(slug)
        return nil unless runs?

        sync_runs.where(source_slug: slug).order(Sequel.desc(:id)).select(*COLUMNS).first
      end

      # One sync or replay row by id (nil when absent or neither).
      def run(id)
        return nil unless runs?

        listed_runs.where(id: Integer(id)).select(*COLUMNS).first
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

      # The counts line of one run row. A replay loads the whole source
      # into a fresh catalogue, so its "added" is what it re-read.
      def counts_line(row)
        day = date(row[:finished_at] || row[:started_at])
        return "#{day}  rebuild replay: #{row[:added].to_i} re-read, #{row[:errored].to_i} quarantined" if replay?(row)

        "#{day}  +#{row[:added].to_i} added  " \
          "~#{row[:updated].to_i} revised  -#{row[:withdrawn_count].to_i} withdrawn"
      end

      # A run that did not succeed, in one line (status and its notes).
      def failure_line(row)
        notes = Store::RunFindings.truncate(row[:notes])
        "#{date(row[:started_at])}  #{row[:status].to_s.upcase}#{" — #{notes}" if notes}"
      end

      # The run's findings as indented lines; a run with none says so —
      # except a failed run, which records none: it names the failure's
      # class and where its log is instead (#failure_detail).
      def finding_lines(row, indent:)
        list = findings(row)
        return ["#{indent}#{failure_detail(row)}"] if list.empty? && row[:status] == FAILED
        # A run whose row counts quarantines it did not name (a replay
        # before replays kept their findings, a sync before findings were).
        if list.empty? && row[:errored].to_i.positive?
          return ["#{indent}#{row[:errored].to_i} quarantined; this run did not record their names"]
        end
        return ["#{indent}no findings recorded"] if list.empty?

        Store::RunFindings.lines(list, indent: indent)
      end

      # A failed run in one line: the class of the error that ended it,
      # read from the log of the run card that ran it (the ledger keeps
      # only the message), and that log's path.
      def failure_detail(row)
        log = card_log(row)
        return NO_CARD_LINE if log.nil?

        klass = error_class(log, row[:notes])
        klass ? "failed with #{klass} — its log: #{log}" : "failed — its class is not in its log: #{log}"
      end

      def date(value)
        return "????-??-??" if value.nil?

        time(value).to_date.iso8601
      end

      private

      def sync_runs = @ledger[:runs].where(kind: SYNC)

      def listed_runs = @ledger[:runs].where(kind: [SYNC, REPLAY])

      # The log of the newest load/sync card of the row's source whose run
      # spans the row's start; nil when none (or its log is gone).
      def card_log(row)
        started = time(row[:started_at])
        card = @cards.call.select { |candidate| covers?(candidate, row[:source_slug], started) }
                          .max_by(&:started_at)
        card.log if card&.log && File.file?(card.log)
      end

      def covers?(card, slug, started)
        return false unless SYNC_CARD_KINDS.include?(card.kind) && card.scope == slug && card.started_at

        ended = card.finished_at || card.heartbeat_at || card.started_at
        started.between?(card.started_at - CARD_SLACK_SECONDS, ended + CARD_SLACK_SECONDS)
      end

      # The class on the log's error line — the one carrying the run's own
      # message when the ledger holds it, else the last such line.
      def error_class(log, message)
        lines = tail(log).lines.filter_map { |line| line.chomp.match(ERROR_LINE) }
        own = message && lines.reverse.find { |match| match[:message].end_with?(message.to_s) }
        (own || lines.last)&.[](:class)
      end

      def tail(path)
        File.open(path, "rb") do |file|
          file.seek([file.size - LOG_TAIL_BYTES, 0].max)
          file.read.force_encoding(Encoding::UTF_8).scrub
        end
      rescue SystemCallError, IOError
        ""
      end

      def time(value) = value.is_a?(Time) ? value : Time.parse(value.to_s)

      def batch_rank(row)
        return 0 unless row[:status] == SUCCEEDED

        failing = findings(row)
        (Store::RunFindings::KINDS - Store::RunFindings::NOTICES).any? { |kind| failing.count(kind).positive? } ? 1 : 2
      end
    end
  end
end
