# frozen_string_literal: true

require_relative "../store"
require_relative "../store/backup_runs"

module Nabu
  module Ops
    # The backup-age probe of `rake boards:check`: each copy's last
    # VERIFIED backup (Store::BackupRuns — the nightly generation on the
    # backup volume, the whole-library export for the second box) against
    # its threshold. An overdue copy, or one never verified, is a finding
    # (STALE, the task fails); a copy within its threshold is a note line.
    #
    # Read-only: the ledger is opened read-only and never migrated. A box
    # with no ledger, a ledger that predates the backup table, or a box
    # that keeps no backups (no target configured, no run on record)
    # skips — a public clone or a worktree has nothing to judge.
    class BackupAgeCheck
      Report = Data.define(:skipped, :findings, :notes) do
        def clean? = findings.empty?
      end

      def initialize(ledger_path:, target:, transfer_target: nil, now: Time.now)
        @ledger_path = ledger_path
        @target = target
        @transfer_target = transfer_target
        @now = now
      end

      def run
        return skipped unless File.file?(@ledger_path)

        ledger = Store.connect(@ledger_path, readonly: true)
        alarms = Store::BackupRuns.watched_alarms(ledger, target: @target, transfer_target: @transfer_target, now: @now)
        return skipped if alarms.empty?

        Report.new(skipped: false, findings: alarms.select(&:loud?).map { |alarm| alarm.line.delete_prefix("⚠ ") },
                   notes: alarms.reject(&:loud?).map(&:line))
      ensure
        ledger&.disconnect
      end

      private

      def skipped = Report.new(skipped: true, findings: [], notes: [])
    end
  end
end
