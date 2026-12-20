# frozen_string_literal: true

require "test_helper"

module Store
  # Nabu::Store::BackupRuns — every backup is a ledger row: opened at the
  # start (kind, target, generation, pid), closed with what it carried and
  # whether the copy was verified. The alarm reads the latest VERIFIED row
  # of each copy and turns its age into one line, loud past the threshold.
  class BackupRunsTest < Minitest::Test
    include StoreTestDB

    BackupRuns = Nabu::Store::BackupRuns
    NOW = Time.utc(2026, 12, 13, 12, 0, 0)

    def setup
      @ledger = ledger_test_db
    end

    def run!(kind: "volume", at: NOW - 86_400, verified: true, status: "succeeded", target: "/Volumes/B/nabu")
      id = BackupRuns.start!(@ledger, kind: kind, target: target, generation: "20261212T120000Z", at: at)
      BackupRuns.finish!(@ledger, id, status: status, verified: verified, files: 3, bytes: 4096,
                                      sections: { "canonical" => { "files" => 2, "bytes" => 4000 } },
                                      homes: [{ "name" => "ledger", "path" => "local/history.sqlite3" }],
                                      at: at + 60)
      id
    end

    def test_start_opens_a_running_row_and_finish_closes_it_with_the_set
      id = BackupRuns.start!(@ledger, kind: "volume", target: "/Volumes/B/nabu", generation: "g1", at: NOW)
      row = @ledger[BackupRuns::TABLE].where(id: id).first
      assert_equal "running", row[:status]
      assert_equal Process.pid, row[:pid]
      refute row[:verified]

      BackupRuns.finish!(@ledger, id, status: "succeeded", verified: true, files: 3, bytes: 4096,
                                      sections: { "local" => { "files" => 3, "bytes" => 4096 } },
                                      homes: [], at: NOW + 5)
      row = @ledger[BackupRuns::TABLE].where(id: id).first
      assert_equal "succeeded", row[:status]
      assert row[:verified]
      assert_equal 4096, row[:bytes]
      assert_equal({ "local" => { "files" => 3, "bytes" => 4096 } }, JSON.parse(row[:sections]))
      assert_equal "2026-12-13T12:00:05Z", row[:finished_at]
    end

    def test_a_refusal_is_recorded_with_its_reason
      id = BackupRuns.start!(@ledger, kind: "volume", target: "/Volumes/B/nabu", at: NOW)
      BackupRuns.refuse!(@ledger, id, "volume not mounted", at: NOW)
      row = @ledger[BackupRuns::TABLE].where(id: id).first
      assert_equal "refused", row[:status]
      assert_equal "volume not mounted", row[:notes]
    end

    def test_a_fresh_verified_backup_reads_quietly
      run!
      alarm = BackupRuns.alarms(@ledger, now: NOW).find { |each| each.kind == "volume" }
      refute_predicate alarm, :loud?
      assert_match(%r{backup: last verified 2026-12-12 \(1 day ago\) → /Volumes/B/nabu}, alarm.line)
    end

    def test_a_backup_past_the_threshold_is_loud
      run!(at: NOW - (8 * 86_400))
      alarm = BackupRuns.alarms(@ledger, now: NOW).find { |each| each.kind == "volume" }
      assert_predicate alarm, :loud?
      assert_match(/⚠ backup: the last verified backup is 8 days old .* past the 7-day threshold/, alarm.line)
      assert_match(%r{bin/nabu backup}, alarm.line)
    end

    def test_an_unverified_run_does_not_count
      run!(at: NOW - (10 * 86_400))
      run!(at: NOW - 3_600, verified: false, status: "failed")
      alarm = BackupRuns.alarms(@ledger, now: NOW).find { |each| each.kind == "volume" }
      assert_predicate alarm, :loud?, "a newer FAILED run never resets the clock"
      assert_match(/10 days old/, alarm.line)
      assert_match(/the latest run .*failed/, alarm.line)
    end

    def test_no_record_at_all_is_loud_for_both_copies
      alarms = BackupRuns.alarms(@ledger, now: NOW)
      assert_equal %w[volume transfer], alarms.map(&:kind)
      assert alarms.all?(&:loud?)
      assert_match(/no verified backup on record/, alarms.first.line)
      assert_match(/no verified second copy on record .*reconstruct backupset --whole --export/, alarms.last.line)
    end

    def test_the_second_copy_has_its_own_longer_threshold
      run!(kind: "transfer", at: NOW - (20 * 86_400), target: "/Volumes/Drive/nabu")
      alarm = BackupRuns.alarms(@ledger, now: NOW).find { |each| each.kind == "transfer" }
      refute_predicate alarm, :loud?
      assert_match(%r{second copy: last verified 2026-11-23 \(20 days ago\) → /Volumes/Drive/nabu}, alarm.line)

      run!(kind: "transfer", at: NOW - (31 * 86_400), target: "/Volumes/Drive/nabu")
      @ledger[BackupRuns::TABLE].where(kind: "transfer").order(:id).first.then do |row|
        @ledger[BackupRuns::TABLE].where(id: row[:id]).delete
      end
      alarm = BackupRuns.alarms(@ledger, now: NOW).find { |each| each.kind == "transfer" }
      assert_predicate alarm, :loud?
      assert_match(/past the 30-day threshold/, alarm.line)
    end

    # The command an alarm prints must run as printed: never a
    # placeholder path. The transport drive's folder comes from the
    # settings (backup.transfer) when set, else from the last recorded
    # export; with neither, the line says what is missing instead.
    def test_the_second_copy_command_names_the_drive_from_the_settings
      line = BackupRuns.alarms(@ledger, now: NOW, transfer_target: "/Volumes/Carry/nabu").last.line
      assert_includes line, "run: bin/nabu reconstruct backupset --whole --export /Volumes/Carry/nabu"
      refute_includes line, "<"
    end

    def test_the_second_copy_command_falls_back_to_the_last_recorded_export
      run!(kind: "transfer", at: NOW - (40 * 86_400), target: "/Volumes/Drive/nabu")
      line = BackupRuns.alarms(@ledger, now: NOW).last.line
      assert_includes line, "run: bin/nabu reconstruct backupset --whole --export /Volumes/Drive/nabu"
    end

    def test_the_second_copy_command_says_what_is_missing_with_no_drive_known
      line = BackupRuns.alarms(@ledger, now: NOW).last.line
      refute_includes line, "<drive>"
      refute_match(%r{/Volumes/}, line)
      assert_match(/--export with a folder on the transport drive .*backup\.transfer.*settings\.yml/, line)
    end

    def test_a_nil_or_pre_migration_ledger_says_nothing_and_writes_nothing
      assert_empty BackupRuns.alarms(nil, now: NOW)
      assert_nil BackupRuns.start!(nil, kind: "volume", target: "/x")
      old = Sequel.sqlite
      assert_empty BackupRuns.alarms(old, now: NOW)
    end

    # A box with no target and no record is not watched (a public clone,
    # a temp library); a configured target or any row makes it watched.
    def test_only_a_box_that_keeps_backups_is_watched
      assert_empty BackupRuns.watched_alarms(@ledger, target: nil, now: NOW)
      assert_equal 2, BackupRuns.watched_alarms(@ledger, target: "/Volumes/B/nabu", now: NOW).size
      run!
      assert_equal 2, BackupRuns.watched_alarms(@ledger, target: nil, now: NOW).size
      line = BackupRuns.watched_alarms(@ledger, target: nil, transfer_target: "/Volumes/Carry/nabu", now: NOW).last.line
      assert_includes line, "--export /Volumes/Carry/nabu"
    end

    def test_recent_lists_the_latest_rows_newest_first
      run!(at: NOW - (3 * 86_400))
      run!(at: NOW - 86_400, verified: false, status: "failed")
      rows = BackupRuns.recent(@ledger, limit: 5)
      assert_equal(%w[failed succeeded], rows.map { |row| row[:status] })
    end
  end
end
