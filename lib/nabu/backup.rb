# frozen_string_literal: true

require "English"
require "fileutils"
require_relative "byte_progress"
require_relative "backup/tree_check"
require_relative "backup/generations"
require_relative "backup/instance_homes"
require_relative "backup/export_record"
require_relative "ops/space_forecast"
require_relative "ops/reconstruction/backup_set"

module Nabu
  # `nabu backup` — the concept's unmet promise made real (architecture §8,
  # P7-2): a file-level rsync snapshot of everything that is NOT re-derivable,
  # to a config-driven external-volume target — as dated, hard-linked
  # GENERATIONS, each verified against the live tree and recorded in the
  # ledger, so a backup is known to have run.
  #
  # == The backup set (the P70 two-folder contract)
  #
  # REQUIRED — the only non-derived data:
  # - canonical/  — the permanent asset, INCLUDING every `.attic/` (files
  #   upstream scrapped that survive nowhere else). File-level rsync copies the
  #   attic for free; a per-slug git mirror would MISS it (the attic is a plain
  #   dir inside the working tree, not a branch), which is exactly why the
  #   promise is "restorable from an rsync backup", not "from the git remotes".
  # - config/ — every decision: the registries, rules/overrides/postures,
  #   lect rulings, grants, creep acceptances, the box profile.
  # - local/ — the instance, whole: the ledger, the semantic vectors, the
  #   mined layers, the owner shelves and the instance config (InstanceHomes
  #   names each home from its gateway; every run states them with sizes).
  #
  # NOTHING UNDER db/ SHIPS, EVER (owner ruling 2026-08-16, closing
  # the db/ convenience tier): everything under db/ regenerates via
  # `nabu rebuild` from the permanent folders — restore is
  # clone-the-repo, rsync the folders back, rebuild. The tier existed as
  # a restore-time shortcut ("a file copy beats hours of rebuild") and
  # hauled 118 GB of derived db into every backup and every drill
  # workspace; two crashed drills drained the boot disk to 100% before
  # the tier's cost was ever stated. A pre-P71 box whose ledger still
  # sits at db/history.sqlite3 (non-derivable history, no other copy) is
  # REFUSED up front — silently excluding the only copy would be the
  # disaster — and told to `nabu migrate-local` first: the ledger is a
  # local artifact and rides inside the local/ section. The semantic
  # vectors (time-heavy, embed-only) ride there too, beside the mined
  # layers; an old-layout db/vectors.sqlite3 is moved home before the
  # copy, or the backup refuses while a process holds it.
  #
  # == The mount-point guard (owner-mandated 2026-07-07)
  #
  # The target is a path under a mounted external volume
  # (`/Volumes/NabuBackup/nabu`). If that volume is NOT mounted, the path is a
  # bare directory on the boot disk, and an unguarded rsync would silently
  # "back up" onto the boot disk — then the real volume, once mounted, is
  # shadowed by that stale directory. Classic, catastrophic. So before any
  # rsync we verify the target lives on a REAL mount point (its volume root's
  # device id differs from the volume root's parent — a genuine mount, not a
  # same-disk directory). `--allow-unmounted` bypasses the guard for
  # deliberately-local targets (the drill, tests, a same-disk scratch copy).
  # A target inside the library itself is refused whatever the flags.
  #
  # == Generations, the run, and its record
  #
  # One run, in order — every step inside the one command:
  #   1. the ledger row opens (Store::BackupRuns; a dry run records nothing);
  #   2. the guards (no target, mount, inside the library, ledger home,
  #      vectors home) — a refusal closes the row "refused" with its reason;
  #   3. MEASURE: each section's files and bytes, and the bytes the new
  #      generation must store afresh against its link base (TreeCheck);
  #      the SPACE PREFLIGHT refuses when the target's volume lacks that
  #      need × NEED_HEADROOM;
  #   4. COPY: each section rsyncs into TARGET/generations/<UTC stamp>/<name>
  #      with --link-dest at the base generation's copy, so an unchanged
  #      file is a hard link, never a second copy (Generations);
  #   5. VERIFY: each section's live tree against its copy (TreeCheck);
  #   6. the generation's marker is written (the copy is complete), the
  #      retention rule prunes — only after a VERIFIED run — and the row
  #      closes with the sections, the instance homes, the sizes and the
  #      verdict.
  # Steps 3–5 each show one live progress line (ByteProgress).
  #
  # `-a --delete` is scoped to each section's own directory inside the new
  # generation, NEVER to the volume root, so a stray file beside the target
  # is never touched. `--dry-run` measures and prices the run and changes
  # nothing.
  #
  # == WAL sidecars (P17-7)
  #
  # The ledger runs journal_mode=WAL (Store, architecture §5), so while a
  # connection is open a `history.sqlite3-wal` beside it holds recently
  # committed transactions the main file does not yet contain (plus a
  # `-shm` index). The local/ DIRECTORY copy carries live sidecars for
  # free, and each generation is written fresh, so no stale sidecar ever
  # sits beside a newer main file in a generation (restoring an OUTDATED
  # -wal next to a NEWER main file would make SQLite replay old frames over
  # newer data). A backup taken while a writer is mid-transaction can still
  # tear ACROSS files, exactly as it could pre-WAL — the drill (`rake
  # ops:drill`) is the proof either way; the verification counts such
  # files as changed during the copy.
  class Backup
    # Raised when the backup cannot safely proceed (no target configured, or the
    # mount-point guard tripped). Loud on purpose — a refused backup is a
    # feature, a silent one is a disaster.
    class Error < Nabu::Error; end

    # const: generations kept by the retention rule — a week of nightly
    # copies; unchanged files are shared by hard link, so a generation
    # costs only what changed that day.
    KEEP = 7

    # const: the space preflight's margin over the measured new bytes
    # (directories, the marker, files that grow during the copy).
    NEED_HEADROOM = 1.1

    # One section's measured plan: its link base and TreeCheck::Measure
    # (nil when the source is absent).
    Planned = Data.define(:section, :base, :measure)

    # One member of the backup set — always a directory whose CONTENTS
    # rsync (with --delete, scoped to its own directory in the generation).
    # +dir+: its directory name inside a generation.
    Section = Data.define(:name, :source, :dir)

    # What one section's rsync did (or would do, under --dry-run).
    # status: :ok | :skipped (source absent) | :failed (rsync nonzero).
    # +base+: the link base it was copied against; +need+: its new bytes.
    SectionResult = Data.define(:name, :source, :dest, :status, :files, :bytes, :duration, :detail, :base,
                                :need) do
      def ok? = status != :failed
      def ran? = status == :ok
    end

    # The whole run. ok? iff no section failed and (a real run) the copy
    # verified. +generation+: the generation's directory; +checks+: name →
    # TreeCheck::Check; +pruned+: generation names the retention removed.
    Result = Data.define(:target, :dry_run, :sections, :duration, :generation, :checks, :pruned, :homes,
                         :free) do
      def initialize(target:, dry_run:, sections:, duration:, generation: nil, checks: {}, pruned: [], homes: [],
                     free: nil)
        super
      end

      def verified? = !dry_run && sections.none? { |s| s.status == :failed } && checks.values.all?(&:clean?)
      def ok? = sections.none? { |section| section.status == :failed } && (dry_run || verified?)
      def failed = sections.select { |section| section.status == :failed }
      def files = sections.sum(&:files)
      def bytes = sections.sum(&:bytes)
      def need = sections.sum(&:need)
    end

    def initialize(config:, target: nil, dry_run: false, allow_unmounted: false, shell: Nabu::Shell,
                   stat: File.method(:stat), ledger: nil, progress: ByteProgress::Null.new,
                   free_bytes: Ops::SpaceForecast.method(:free_bytes), now: -> { Time.now }, keep: KEEP)
      @config = config
      @target = (target && !target.to_s.strip.empty? ? File.expand_path(target.to_s) : config.backup_target)
      @dry_run = dry_run
      @allow_unmounted = allow_unmounted
      @shell = shell
      @stat = stat
      @ledger = ledger
      @progress = progress
      @free_bytes = free_bytes
      @now = now
      @keep = keep
    end

    attr_reader :target

    # The run (class note). Raises Backup::Error for the up-front refusals
    # (closing the ledger row "refused"); a per-section rsync failure or a
    # failed verification is captured in the Result so the report is
    # honest and the CLI can still exit nonzero.
    def run
      started = clock
      @generations = @target && Generations.new(@target)
      @name = @generations&.fresh_name(@now.call)
      open_row
      guard!
      plan = measure
      guard_space!(plan)
      return planned(plan, started) if @dry_run

      finish(verify(copy(plan)), started)
    rescue Error => e
      Store::BackupRuns.refuse!(@ledger, @row, e.message)
      @row = nil
      raise
    ensure
      Store::BackupRuns.fail!(@ledger, @row, "interrupted: #{$ERROR_INFO&.message}") if @row && @open
    end

    # Exposed for the CLI's pre-flight message and for direct guard tests.
    def mounted?
      MountGuard.mounted?(@target, stat: @stat)
    end

    private

    def open_row
      return if @dry_run || @ledger.nil?

      @row = Store::BackupRuns.start!(@ledger, kind: "volume", target: @target || "(no target)", generation: @name)
      @open = true
    end

    def guard!
      if @target.nil?
        raise Error,
              "backup: no target — set backup.target in local/config/settings.yml (the box overlay) or pass --to PATH"
      end

      guard_mount!
      guard_inside_library!
      guard_ledger_home!
      guard_vectors_home!
    end

    def guard_mount!
      return if @allow_unmounted
      return if mounted?

      raise Error,
            "backup: volume not mounted — refusing to back up onto the boot disk. " \
            "The target #{@target} is not on a mounted external volume. Mount it, " \
            "or pass --allow-unmounted for a deliberately-local target."
    end

    # A target that IS the library root, or lies inside one of the
    # copied folders, would copy the library into itself.
    def guard_inside_library!
      root = File.expand_path("..", @config.config_dir)
      target = real(@target)
      inside = sections.map { |section| real(section.source) }.any? do |dir|
        target == dir || target.start_with?("#{dir}/")
      end
      return unless inside || target == real(root)

      raise Error, "backup: the target #{@target} is inside the library (#{root}) — give a path on the backup volume"
    end

    # The path with its nearest existing ancestor resolved (/var and
    # /private/var name one directory).
    def real(path)
      path = File.expand_path(path)
      return File.realpath(path) if File.exist?(path)

      parent = File.dirname(path)
      parent == path ? path : File.join(real(parent), File.basename(path))
    end

    # A pre-P71 box's ledger sits at db/history.sqlite3 — non-derivable
    # history with no other copy — and NOTHING under db/ ships. Refusing
    # is the only honest move (owner ruling 2026-08-16): a backup that
    # silently omitted the only copy would be the disaster this class
    # exists to prevent.
    def guard_ledger_home!
      return if File.dirname(@config.history_path) == @config.local_dir

      raise Error,
            "backup: the ledger still lives at #{@config.history_path} (pre-P71 layout) and the " \
            "backup ships nothing under db/ — run `nabu migrate-local` to move it into local/, " \
            "then back up."
    end

    # The semantic vectors are time-heavy instance data under local/ (the
    # cost law), carried by the local/ section. A box still holding the old
    # db/vectors.sqlite3 has it moved home here, by the store's own first
    # use (Config#vectors_path); while a process holds it, it cannot move
    # and nothing under db/ ships — refused, never silently missed.
    def guard_vectors_home!
      path = @config.vectors_path
      return if path.start_with?("#{@config.local_dir}/") || !File.exist?(path)

      raise Error,
            "backup: the semantic vectors are still at #{path} (in use; see the line above) and the backup " \
            "ships nothing under db/ — back up again once that process ends: the next nabu command moves them " \
            "into local/."
    end

    def sections
      # P71 — THE THREE-FOLDER CONTRACT (owner rulings 2026-08-10/11):
      # canonical/ (the asset) + config/ (the project definition) +
      # local/ (the instance: owner rulings, grants, profile, the ledger,
      # acquisitions) are the WHOLE permanent set. Everything under db/
      # is derived and NEVER ships (owner ruling 2026-08-16 — class doc);
      # `nabu rebuild` is the restore path for all of it. The ledger
      # rides INSIDE local/ (guard_ledger_home! refuses a pre-P71 box
      # until it migrates).
      [
        Section.new(name: "canonical", source: @config.canonical_dir, dir: "canonical"),
        Section.new(name: "config", source: @config.config_dir, dir: "config"),
        Section.new(name: "local", source: @config.local_dir, dir: "local"),
        # Owner-ruled 2026-08-11: .docs/ — the steering record
        # (decision register, plan docs, surveys) — is owner input with no
        # other copy anywhere. Non-contract (db/ derives from the three
        # folders alone) but backed up by default; absent dir = clean skip.
        Section.new(name: "docs", source: docs_dir, dir: ".docs")
      ]
    end

    # The gitignored owner-steering directory at the tree root.
    def docs_dir
      File.expand_path("../.docs", @config.config_dir)
    end

    def generation_path = @generations.path(@name)

    # -- 3. measure + the space preflight ------------------------------------

    def measure
      @progress.phase("measure", total: nil, count: sections.size)
      plans = sections.map do |section|
        @progress.entry(section.name)
        base = @generations.base_for(section.dir)
        found = (TreeCheck.measure(section.source, base: base) { |b| @progress.add(b) } if File.exist?(section.source))
        @progress.entry_done
        Planned.new(section: section, base: base, measure: found)
      end
      @progress.finish
      plans
    end

    def guard_space!(plan)
      need = (plan.sum { |each| each.measure&.need.to_i } * NEED_HEADROOM).round
      @free = @free_bytes.call(@target)
      return if @free.nil? || need <= @free

      raise Error, "backup: this generation needs ≈ #{ByteProgress.human(need)} on the target's volume " \
                   "(the bytes not already in #{@generations.newest_marked || 'an earlier copy'}, " \
                   "×#{NEED_HEADROOM}) and #{ByteProgress.human(@free)} is free — " \
                   "#{ByteProgress.human(need - @free)} short; free space on the volume first"
    end

    def planned(plan, started)
      results = plan.map do |each|
        next skipped(each) if each.measure.nil?

        result_for(each, :ok, 0.0, nil)
      end
      Result.new(target: @target, dry_run: true, sections: results, duration: clock - started,
                 generation: generation_path, checks: {}, pruned: [], homes: InstanceHomes.for(@config), free: @free)
    end

    # -- 4. copy --------------------------------------------------------------

    def copy(plan)
      FileUtils.mkdir_p(generation_path)
      total = plan.sum { |each| each.measure&.bytes.to_i }
      @copy_started = Time.now
      @progress.phase("copy", total: total, count: plan.size)
      results = plan.map { |each| copy_section(each) }
      @progress.finish
      results
    end

    def copy_section(each)
      return skipped(each) if each.measure.nil?

      started = clock
      @progress.entry(each.section.name, bytes: each.measure.bytes)
      dest = File.join(generation_path, each.section.dir)
      FileUtils.mkdir_p(dest)
      @shell.stream(*rsync_argv(each, dest)) { |line| progress_line(line) }
      @progress.entry_done
      result_for(each, :ok, clock - started, nil)
    rescue Nabu::Shell::Error => e
      @progress.entry_done
      detail = e.stderr.to_s.strip.empty? ? e.message : e.stderr.strip
      result_for(each, :failed, clock - started, detail)
    end

    # The section directory's CONTENTS (trailing slash) into its own
    # directory of the generation, hard-linking what the base already holds.
    def rsync_argv(each, dest)
      argv = ["rsync", "-a", "--delete", Ops::Reconstruction::BackupSet::OUT_FORMAT]
      argv << "--link-dest=#{each.base}" if each.base
      argv << File.join(each.section.source, "") << dest
    end

    # rsync's "<bytes> <name>" line per item (BackupSet::OUT_FORMAT).
    def progress_line(line)
      bytes, name = line.split(" ", 2)
      @progress.add(bytes.to_i) if bytes&.match?(/\A\d+\z/) && name && !name.chomp.end_with?("/")
    end

    def result_for(each, status, duration, detail)
      SectionResult.new(name: each.section.name, source: each.section.source,
                        dest: @name && File.join(generation_path, each.section.dir), status: status,
                        files: each.measure.files, bytes: each.measure.bytes, duration: duration,
                        detail: detail, base: each.base, need: each.measure.need)
    end

    def skipped(each)
      SectionResult.new(name: each.section.name, source: each.section.source,
                        dest: File.join(generation_path, each.section.dir), status: :skipped, files: 0, bytes: 0,
                        duration: 0.0, detail: "source absent", base: nil, need: 0)
    end

    # -- 5. verify ------------------------------------------------------------

    def verify(results)
      ran = results.reject { |section| section.status == :skipped }
      @progress.phase("verify", total: ran.sum(&:bytes), count: ran.size)
      checks = ran.to_h do |section|
        @progress.entry(section.name, bytes: section.bytes)
        check = TreeCheck.compare(section.source, section.dest, before: @copy_started) { |b| @progress.add(b) }
        @progress.entry_done
        [section.name, check]
      end
      @progress.finish
      [results, checks]
    end

    # -- 6. marker, retention, the record -------------------------------------

    def finish(copied, started)
      results, checks = copied
      homes = InstanceHomes.for(@config)
      result = Result.new(target: @target, dry_run: false, sections: results, duration: clock - started,
                          generation: generation_path, checks: checks, pruned: [], homes: homes, free: @free)
      @generations.write_marker(@name, marker(result))
      pruned = result.verified? ? @generations.prune!(keep: @keep, current: @name) : []
      result = result.with(pruned: pruned)
      close_row(result)
      result
    end

    def marker(result)
      { "generation" => @name, "verified" => result.verified?, "finished_at" => Time.now.utc.iso8601,
        "files" => result.files, "bytes" => result.bytes, "sections" => section_record(result),
        "homes" => home_record(result.homes) }
    end

    def section_record(result)
      result.sections.to_h do |section|
        check = result.checks[section.name]
        [section.name, { "status" => section.status.to_s, "files" => section.files, "bytes" => section.bytes,
                         "new_bytes" => section.need, "changed_during_copy" => check&.changed,
                         "mismatches" => check&.mismatch_count, "detail" => section.detail }.compact]
      end
    end

    def home_record(homes)
      local = "#{@config.local_dir}/"
      homes.map do |home|
        { "name" => home.name, "path" => "local/#{home.path.delete_prefix(local)}", "present" => home.present,
          "bytes" => home.bytes, "writer" => home.writer }
      end
    end

    def close_row(result)
      return if @row.nil?

      notes = unless result.verified?
                failed = result.failed.map(&:name)
                short = result.checks.reject { |_, check| check.clean? }.keys
                [("rsync failed: #{failed.join(', ')}" unless failed.empty?),
                 ("copy differs from the live tree: #{short.join(', ')}" unless short.empty?)].compact.join("; ")
              end
      Store::BackupRuns.finish!(@ledger, @row, status: result.ok? ? "succeeded" : "failed",
                                               verified: result.verified?, files: result.files, bytes: result.bytes,
                                               sections: section_record(result), homes: home_record(result.homes),
                                               notes: notes)
      @open = false
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    # Mount-point detection (owner-mandated). Ascends from the target's nearest
    # existing ancestor to its volume root — the first directory whose device id
    # differs from its parent's (a genuine mount point). A target on the boot
    # disk ascends all the way to "/" with no device change, so its volume root
    # IS "/", which is not an acceptable external destination. Injectable +stat+
    # keeps it unit-testable (simulate a mounted volume by stubbing the device
    # comparison — no hdiutil, no /Volumes, in the suite).
    module MountGuard
      module_function

      def mounted?(target, stat: File.method(:stat))
        mount_point(File.expand_path(target), stat) != "/"
      end

      def mount_point(path, stat)
        current = nearest_existing(path)
        current = File.dirname(current) while current != "/" && same_device?(current, File.dirname(current), stat)
        current
      end

      def nearest_existing(path)
        path = File.dirname(path) until File.exist?(path)
        File.realpath(path)
      end

      def same_device?(one, two, stat)
        stat.call(one).dev == stat.call(two).dev
      end
    end
  end
end
