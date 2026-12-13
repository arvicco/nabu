# frozen_string_literal: true

require "find"

module Nabu
  class Backup
    # The two walks a backup makes over a section's live tree, by file
    # metadata only (lstat: size, mtime, link target) — the same quick
    # check rsync itself uses to decide a file is unchanged:
    #
    # - #measure, BEFORE the copy: the files and bytes the section holds,
    #   and the bytes the new generation must store afresh (+need+) — every
    #   file the base generation does not already hold at the same size and
    #   mtime (those become hard links and cost no space);
    # - #compare, AFTER the copy: every file that existed before the copy
    #   began must be in the copy at the same size and mtime (a symlink with
    #   the same target). A file whose mtime is at or after the copy's start
    #   was written during the run (a live ledger, a running crawl): it is
    #   counted as +changed+, never as a failure, since the copy may
    #   rightly hold either state. Extra files in the copy are not judged
    #   (a fresh generation directory holds nothing rsync did not put there).
    #
    # +skip+: relative path prefixes left out of both walks (an export's
    # runner state, which the copy deliberately rewrites or omits).
    module TreeCheck
      # +need+: bytes the copy must store beyond the base's hard links.
      Measure = Data.define(:files, :bytes, :need)

      # +mismatches+ lists at most SHOWN relative paths; the count is whole.
      Check = Data.define(:files, :checked, :changed, :mismatches, :mismatch_count) do
        def clean? = mismatch_count.zero?
      end

      SHOWN = 20

      module_function

      # Walk +root+ (a directory or a single file); +base+: the matching
      # path in the previous generation (nil: everything is new). Yields
      # each file's size as it is measured (the progress seam).
      def measure(root, base: nil, skip: [])
        files = 0
        bytes = 0
        need = 0
        each_file(root, skip) do |rel, stat|
          files += 1
          size = stat.symlink? ? 0 : stat.size
          bytes += size
          need += size unless base && same?(stat, at(base, rel), at(root, rel))
          yield size if block_given?
        end
        Measure.new(files: files, bytes: bytes, need: need)
      end

      # Compare +root+ against its +copy+; +before+: the copy's start.
      # Yields each checked file's size (the progress seam).
      def compare(root, copy, before:, skip: [])
        files = 0
        checked = 0
        changed = 0
        mismatches = []
        count = 0
        each_file(root, skip) do |rel, stat|
          files += 1
          yield(stat.symlink? ? 0 : stat.size) if block_given?
          next changed += 1 if stat.mtime >= before

          checked += 1
          next if same?(stat, at(copy, rel), at(root, rel))

          count += 1
          mismatches << rel if mismatches.size < SHOWN
        end
        Check.new(files: files, checked: checked, changed: changed, mismatches: mismatches, mismatch_count: count)
      end

      # Whether +other+ holds the file +stat+ describes: a regular file of
      # the same size and whole-second mtime, or a symlink to the same
      # target.
      def same?(stat, other, source)
        theirs = File.lstat(other)
        if stat.symlink?
          theirs.symlink? && File.readlink(other) == File.readlink(source)
        else
          theirs.file? && theirs.size == stat.size && theirs.mtime.to_i == stat.mtime.to_i
        end
      rescue SystemCallError
        false
      end

      # A walk's relative path joined to a root ("" is the root itself, a
      # single-file walk).
      def at(dir, rel) = rel.empty? ? dir : File.join(dir, rel)

      # Yields [relative path, lstat] for every file and symlink under
      # +root+ ("" for a root that is itself a file). Directories are
      # walked, not yielded; a path that vanishes mid-walk is skipped.
      def each_file(root, skip)
        return unless File.exist?(root) || File.symlink?(root)

        if !File.directory?(root) || File.symlink?(root)
          yield "", File.lstat(root)
          return
        end

        prefix = "#{root.chomp('/')}/"
        Find.find(root) do |path|
          next if path == root

          rel = path.delete_prefix(prefix)
          Find.prune if skip.any? { |skipped| rel == skipped || rel.start_with?("#{skipped}/") }
          stat = File.lstat(path)
          next if stat.directory?

          yield rel, stat
        rescue Errno::ENOENT
          next
        end
      end
    end
  end
end
