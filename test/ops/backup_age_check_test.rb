# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/backup_age_check"

module Ops
  # Nabu::Ops::BackupAgeCheck — the boards:check probe that fails on an
  # overdue backup. Ledgers are real files in a temp dir (the probe opens
  # them read-only, as the rake task does).
  class BackupAgeCheckTest < Minitest::Test
    NOW = Time.utc(2026, 12, 13, 12)

    def setup
      @dir = Dir.mktmpdir("nabu-backup-age")
      @path = File.join(@dir, "history.sqlite3")
    end

    def teardown
      FileUtils.remove_entry(@dir)
    end

    def check(target: "/Volumes/B/nabu", transfer_target: nil)
      Nabu::Ops::BackupAgeCheck.new(ledger_path: @path, target: target, transfer_target: transfer_target,
                                    now: NOW).run
    end

    def seed(kind, days_ago)
      ledger = Nabu::Store::Ledger.open!(@path)
      at = NOW - (days_ago * 86_400)
      id = Nabu::Store::BackupRuns.start!(ledger, kind: kind, target: "/Volumes/B/nabu", at: at)
      Nabu::Store::BackupRuns.finish!(ledger, id, status: "succeeded", verified: true, at: at)
    ensure
      ledger&.disconnect
    end

    def test_an_overdue_backup_is_a_finding
      seed("volume", 9)
      seed("transfer", 3)
      report = check
      refute_predicate report, :clean?
      assert_equal 1, report.findings.size
      assert_match(/^backup: the last verified backup is 9 days old/, report.findings.first)
      assert_match(/^second copy: last verified/, report.notes.first)
    end

    def test_fresh_copies_are_clean_with_notes
      seed("volume", 1)
      seed("transfer", 10)
      report = check
      assert_predicate report, :clean?
      assert_equal 2, report.notes.size
    end

    def test_no_ledger_or_a_box_without_backups_skips
      assert_predicate check, :skipped
      Nabu::Store::Ledger.open!(@path).disconnect
      assert_predicate check(target: nil), :skipped
      refute_predicate check, :clean?, "a configured target with no run on record fails"
    end

    # The finding's command runs as printed: the settings' transport drive.
    def test_the_second_copy_finding_names_the_settings_drive
      seed("volume", 1)
      Nabu::Store::Ledger.open!(@path).disconnect
      finding = check(transfer_target: "/Volumes/Carry/nabu").findings.first
      assert_includes finding, "--export /Volumes/Carry/nabu"
    end
  end
end
