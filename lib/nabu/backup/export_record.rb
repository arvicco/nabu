# frozen_string_literal: true

require "pathname"
require_relative "tree_check"
require_relative "../byte_progress"

module Nabu
  class Backup
    # The second copy's record. The two-box plan already moves the whole
    # library between boxes on a transport drive — `nabu reconstruct
    # backupset --whole --export DIR` on this box, `nabu reconstruct
    # receive` on the other (docs/reconstruction.md §7) — so the second
    # backup copy IS that export: no new transport. What the export lacked
    # was a record a check can read. A WHOLE export (no scope) now opens a
    # "transfer" row in the backup ledger before it copies, checks the copy
    # against the live tree when it ends (TreeCheck, file by file: every
    # file present when the copy began is on the drive at the same size and
    # mtime) and closes the row verified or not. A scoped export moves part
    # of the library and is not a backup of it: it records nothing.
    #
    # Runner state the export deliberately rewrites or leaves behind is not
    # judged (SCRUBBED, inside the instance): the run cards carried as
    # stopped, the run requests with their open runs closed, the crawl pid
    # files and stop flags (Reconstruction::Carry).
    class ExportRecord
      SCRUBBED = %w[runs config/run_requests trickle].freeze

      # The export's verdict: per-group checks and the line the CLI prints.
      Verdict = Data.define(:checks) do
        def verified? = checks.values.all?(&:clean?)
        def files = checks.values.sum(&:files)

        def line
          if verified?
            changed = checks.values.sum(&:changed)
            note = changed.positive? ? " (#{changed} changed during the copy)" : ""
            return "second copy: verified — all #{files} files present when the copy began are on the drive#{note}"
          end

          count = checks.values.sum(&:mismatch_count)
          shown = checks.values.flat_map(&:mismatches).first(5).join(", ")
          "⚠ second copy: NOT verified — #{count} file(s) differ from the live tree (#{shown}); export again"
        end
      end

      def initialize(ledger:, result:, root:, dest:, progress: ByteProgress::Null.new)
        @ledger = ledger
        @result = result
        @root = File.expand_path(root)
        @dest = dest
        @progress = progress
      end

      # Whether this export is a second copy (whole, unscoped).
      def second_copy? = @result.whole && @result.scope.nil?

      def open!
        return unless second_copy?

        @row = Store::BackupRuns.start!(@ledger, kind: "transfer", target: @dest)
      end

      # Check the copy, close the row; returns the Verdict (nil when this
      # export is not a second copy).
      def close!(copy_started:)
        return nil unless second_copy?

        checks = check(copy_started)
        verdict = Verdict.new(checks: checks)
        Store::BackupRuns.finish!(@ledger, @row, status: verdict.verified? ? "succeeded" : "failed",
                                                 verified: verdict.verified?, files: verdict.files,
                                                 bytes: @result.total_bytes, sections: section_record(checks),
                                                 notes: verdict.verified? ? nil : verdict.line)
        verdict
      end

      def fail!(error)
        Store::BackupRuns.fail!(@ledger, @row, error.message) if @row
      end

      private

      def check(copy_started)
        @progress.phase("verify", total: @result.total_bytes, count: @result.entries.size)
        checks = Hash.new { |hash, key| hash[key] = [] }
        @result.entries.each do |entry|
          rel = relative(entry.path)
          @progress.entry(rel, bytes: entry.bytes)
          skip = entry.kind == "instance" && File.directory?(entry.path) ? SCRUBBED : []
          one = TreeCheck.compare(entry.path, File.join(@dest, rel), before: copy_started, skip: skip) do |bytes|
            @progress.add(bytes)
          end
          checks[group(entry, rel)] << prefixed(one, rel)
          @progress.entry_done
        end
        @progress.finish
        checks.transform_values { |list| merge(list) }
      end

      def relative(path)
        Pathname(File.expand_path(path)).relative_path_from(Pathname(@root)).to_s
      end

      def group(entry, rel) = entry.kind == "instance" ? "instance" : rel.split("/").first

      # The check's mismatch paths made relative to the library root.
      def prefixed(check, rel)
        check.with(mismatches: check.mismatches.map { |path| path.empty? ? rel : File.join(rel, path) })
      end

      def merge(list)
        TreeCheck::Check.new(files: list.sum(&:files), checked: list.sum(&:checked), changed: list.sum(&:changed),
                             mismatches: list.flat_map(&:mismatches).first(TreeCheck::SHOWN),
                             mismatch_count: list.sum(&:mismatch_count))
      end

      def section_record(checks)
        checks.transform_values do |check|
          { "files" => check.files, "changed_during_copy" => check.changed, "mismatches" => check.mismatch_count }
        end
      end
    end
  end
end
