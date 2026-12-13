# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

module BackupTests
  # Nabu::Backup::ExportRecord — the second copy of the two-box plan is a
  # whole-library export on the transport drive (`reconstruct backupset
  # --whole --export DIR`). The export records itself in the backup ledger
  # as a "transfer" run and checks its copy against the live tree, file by
  # file — runner state the export deliberately rewrites or leaves behind
  # (run cards, approvals, crawl pid files) is not judged.
  class ExportRecordTest < Minitest::Test
    include StoreTestDB

    BackupSet = Nabu::Ops::Reconstruction::BackupSet
    ExportRecord = Nabu::Backup::ExportRecord

    def setup
      @root = Dir.mktmpdir("nabu-export-src")
      @dest = Dir.mktmpdir("nabu-export-dst")
      @ledger = ledger_test_db
      FileUtils.mkdir_p(File.join(@root, "canonical", "corpus"))
      File.write(File.join(@root, "canonical", "corpus", "one.txt"), "Iliad\n")
      FileUtils.mkdir_p(File.join(@root, "local", "runs"))
      File.write(File.join(@root, "local", "history.sqlite3"), "ledger")
      File.write(File.join(@root, "local", "runs", "card.yml"), "state: running\n")
      backdate(@root)
    end

    def teardown
      FileUtils.remove_entry(@root)
      FileUtils.remove_entry(@dest)
    end

    def test_a_whole_export_is_recorded_and_verified
      record = ExportRecord.new(ledger: @ledger, result: result(whole: true), root: @root, dest: @dest)
      record.open!
      started = Time.now
      copy_all
      # The export rewrites the copy's run cards (carried as stopped).
      File.write(File.join(@dest, "local", "runs", "card.yml"), "state: stopped\n")
      verdict = record.close!(copy_started: started)

      assert_predicate verdict, :verified?
      row = @ledger[:backup_runs].first
      assert_equal "transfer", row[:kind]
      assert_equal @dest, row[:target]
      assert_equal "succeeded", row[:status]
      assert row[:verified]
      assert_equal %w[canonical instance], JSON.parse(row[:sections]).keys.sort
      assert_match(/second copy: verified/, verdict.line)
    end

    def test_a_short_copy_is_recorded_unverified
      record = ExportRecord.new(ledger: @ledger, result: result(whole: true), root: @root, dest: @dest)
      record.open!
      started = Time.now
      copy_all
      FileUtils.rm(File.join(@dest, "canonical", "corpus", "one.txt"))
      verdict = record.close!(copy_started: started)

      refute_predicate verdict, :verified?
      row = @ledger[:backup_runs].first
      assert_equal "failed", row[:status]
      refute row[:verified]
      assert_match(%r{canonical/corpus/one\.txt}, verdict.line)
    end

    def test_a_scoped_export_is_not_a_second_copy
      record = ExportRecord.new(ledger: @ledger, result: result(whole: false), root: @root, dest: @dest)
      record.open!
      copy_all
      assert_nil record.close!(copy_started: Time.now)
      assert_equal 0, @ledger[:backup_runs].count
    end

    def test_a_failed_export_closes_its_row
      record = ExportRecord.new(ledger: @ledger, result: result(whole: true), root: @root, dest: @dest)
      record.open!
      record.fail!(Nabu::Error.new("drive unplugged"))
      row = @ledger[:backup_runs].first
      assert_equal "failed", row[:status]
      assert_match(/drive unplugged/, row[:notes])
    end

    private

    def result(whole:)
      entries = [
        BackupSet::Entry.new(path: File.join(@root, "canonical", "corpus"), reason: "tree", bytes: 6,
                             kind: "huge", slug: "corpus"),
        BackupSet::Entry.new(path: File.join(@root, "local"), reason: "instance", bytes: 20,
                             excludes: BackupSet::RUNNER_STATE_EXCLUDES, kind: "instance")
      ]
      BackupSet::Result.new(entries: entries, threshold: 1_800, resync_count: 0, resync_seconds: 0,
                            resync_unmeasured: 0, whole: whole)
    end

    def copy_all
      FileUtils.mkdir_p(File.join(@dest, "canonical"))
      Nabu::Shell.run("rsync", "-a", File.join(@root, "canonical", "corpus"), File.join(@dest, "canonical", ""))
      Nabu::Shell.run("rsync", "-a", File.join(@root, "local"), "#{@dest}/")
    end

    def backdate(dir)
      past = Time.now - 60
      Dir.glob("**/*", base: dir).each { |rel| File.utime(past, past, File.join(dir, rel)) }
    end
  end
end
