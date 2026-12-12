# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu backup` (P7-2). Backups run rsync through Nabu::Shell against tmp
# targets — never a real /Volumes mount, never hdiutil. The mount-point guard
# is exercised against a PINNED device layout, never the runner's: a stat
# function that puts every path on one boot device (guard trips) and one that
# adds a mount boundary at the target (guard passes). The real File.stat is
# never consulted by a guard test — a runner whose $TMPDIR sits on its own
# device (a separate tmpfs/volume) would otherwise make the tmp target look
# mounted and flip the refusal tests.
class BackupTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("nabu-backup-src")
    @target = Dir.mktmpdir("nabu-backup-dst")
    build_source_tree
  end

  def teardown
    FileUtils.remove_entry(@root)
    FileUtils.rm_rf(@target)
  end

  # -- the full backup set --------------------------------------------------

  def test_the_backup_set_is_the_permanent_folders_and_nothing_derived
    result = backup(allow_unmounted: true).run

    assert_predicate result, :ok?
    # canonical/, including the .attic file that exists nowhere else.
    assert_path_exists File.join(@target, "canonical", "corpus", "one.txt")
    assert_path_exists File.join(@target, "canonical", "corpus", ".attic", "gone.txt")
    # the ledger inside local/ (P71 home) + config/ (registry).
    assert_path_exists File.join(@target, "local", "history.sqlite3")
    assert_path_exists File.join(@target, "config", "sources.yml")
    # NOTHING under db/ ships, ever (owner ruling 2026-08-16, closing the
    # convenience tier): db/ re-derives via `nabu rebuild` on
    # restore. The tier hauled 118 GB of derived db into every drill
    # workspace — the 2026-08-15 boot-disk drain.
    refute_path_exists File.join(@target, "db")

    # P71: local/ + the .docs section (owner ruling 2026-08-11) complete the permanent tier
    # (both skip cleanly when absent). Four directory sections, no file
    # sections — the backup set IS the folder set.
    assert_equal %w[canonical config local docs], result.sections.map(&:name)
  end

  # A pre-P71 box's ledger (db/history.sqlite3) is non-derivable history
  # with no other copy — and the backup ships NOTHING under db/. Silently
  # excluding the only copy would be the disaster; the backup REFUSES
  # loudly instead (owner ruling 2026-08-16: convert it into a local
  # artifact — `nabu migrate-local` — then back up).
  def test_a_legacy_ledger_refuses_the_backup_until_migrated
    FileUtils.rm(File.join(@root, "local", "history.sqlite3"))
    write_db_file("history.sqlite3", "SQLite format 3\0legacy")

    error = assert_raises(Nabu::Backup::Error) { backup(allow_unmounted: true).run }
    assert_match(/migrate-local/, error.message, "the refusal names the fix")
    refute_path_exists File.join(@target, "canonical"), "the refusal is up front, before any rsync"
  end

  # The semantic vectors are time-heavy instance data under local/ — the
  # local/ section carries them, sidecars included, with no section of
  # their own.
  def test_the_vectors_ride_inside_the_local_section
    write_local_file("vectors.sqlite3", "SQLite format 3\0vectors")
    write_local_file("vectors.sqlite3-wal", "frames")

    result = backup(allow_unmounted: true).run

    assert_predicate result, :ok?
    assert_equal "SQLite format 3\0vectors", File.read(File.join(@target, "local", "vectors.sqlite3"))
    assert_path_exists File.join(@target, "local", "vectors.sqlite3-wal")
    assert_equal %w[canonical config local docs], result.sections.map(&:name)
  end

  # A box still holding the old db/vectors.sqlite3: the backup moves it
  # home first (the store's first use), so the local/ section carries it.
  def test_an_old_layout_vectors_store_is_moved_home_and_backed_up
    write_db_file("vectors.sqlite3", "SQLite format 3\0vectors")
    Nabu::VectorsHome.holders = ->(_paths) { [] }

    result = nil
    _, err = capture_io { result = backup(allow_unmounted: true).run }

    assert_predicate result, :ok?
    assert_match(/moved the semantic vectors store/, err)
    assert_path_exists File.join(@target, "local", "vectors.sqlite3")
    refute_path_exists File.join(@target, "db")
  ensure
    Nabu::VectorsHome.holders = nil
  end

  # While a process holds the old file it cannot move — and nothing under
  # db/ ships: the backup refuses rather than silently miss the vectors.
  def test_a_held_old_layout_vectors_store_refuses_the_backup
    write_db_file("vectors.sqlite3", "SQLite format 3\0vectors")
    Nabu::VectorsHome.holders = ->(paths) { [[77, "ruby", paths.first]] }

    error = nil
    capture_io { error = assert_raises(Nabu::Backup::Error) { backup(allow_unmounted: true).run } }

    assert_match(/vectors/, error.message)
    assert_match(/pid 77|in use/, error.message)
    refute_path_exists File.join(@target, "canonical"), "the refusal is up front, before any rsync"
  ensure
    Nabu::VectorsHome.holders = nil
  end

  # P70 REVERSAL of the P58-1 note, completed 2026-08-16: the lect journal
  # is DERIVED (rebuild re-mints it from config/lect_rulings.yml + rules +
  # infer-dates) — it never rides in a backup at all, present or not.
  def test_derived_stores_never_ride_even_when_present
    journal = Nabu::Store::LectJournal.open!(config.lects_journal_path)
    Nabu::Store::LectJournal.assign!(journal, urn: "urn:x", code: "lat", lect_id: "lat",
                                              basis: "owner")
    journal.disconnect

    result = backup(allow_unmounted: true).run
    assert_predicate result, :ok?
    refute_path_exists File.join(@target, "db", "lects.sqlite3")
    refute_includes result.sections.map(&:name), "lects"
  end

  # -- WAL sidecars (P17-7; carried by the local/ directory copy) ------------

  def test_live_wal_sidecars_ride_inside_the_local_section
    write_local_file("history.sqlite3-wal", "wal frames")
    write_local_file("history.sqlite3-shm", "shm index")

    result = backup(allow_unmounted: true).run

    assert_predicate result, :ok?
    assert_path_exists File.join(@target, "local", "history.sqlite3-wal")
    assert_path_exists File.join(@target, "local", "history.sqlite3-shm")
  end

  def test_stale_sidecars_at_the_target_are_pruned_by_the_dir_copy
    # First backup copies a live -wal; the source then checkpoints (sidecars
    # vanish); the second backup's --delete must remove the target's stale
    # copy — a restore would otherwise replay OLD wal frames over a NEWER
    # main file.
    write_local_file("history.sqlite3-wal", "old frames")
    backup(allow_unmounted: true).run
    assert_path_exists File.join(@target, "local", "history.sqlite3-wal")

    FileUtils.rm(File.join(@root, "local", "history.sqlite3-wal"))
    result = backup(allow_unmounted: true).run

    assert_predicate result, :ok?
    refute_path_exists File.join(@target, "local", "history.sqlite3-wal"),
                       "a stale -wal at the target corrupts the restore"
    assert_path_exists File.join(@target, "local", "history.sqlite3")
  end

  def test_dry_run_neither_copies_nor_prunes_sidecars
    write_local_file("history.sqlite3-wal", "old frames")
    backup(allow_unmounted: true).run
    FileUtils.rm(File.join(@root, "local", "history.sqlite3-wal"))

    backup(allow_unmounted: true, dry_run: true).run

    assert_path_exists File.join(@target, "local", "history.sqlite3-wal"),
                       "dry-run must not prune the target"
  end

  # -- --delete scoping -----------------------------------------------------

  def test_delete_propagates_within_the_subdir_and_touches_nothing_outside
    # A sentinel BESIDE the nabu target (in the volume root) must survive — we
    # never --delete at the volume root, only inside each section subdir.
    sentinel = File.join(@target, "unrelated.keep")
    File.write(sentinel, "precious")

    backup(allow_unmounted: true).run
    assert_path_exists File.join(@target, "canonical", "corpus", "two.txt")

    # Remove a source file, back up again: it vanishes from the target subdir.
    FileUtils.rm(File.join(@root, "canonical", "corpus", "two.txt"))
    backup(allow_unmounted: true).run

    refute_path_exists File.join(@target, "canonical", "corpus", "two.txt")
    assert_path_exists File.join(@target, "canonical", "corpus", "one.txt")
    assert_path_exists sentinel, "a file beside the target must never be swept"
    assert_equal "precious", File.read(sentinel)
  end

  # -- dry-run --------------------------------------------------------------

  def test_dry_run_changes_nothing
    before = target_snapshot

    result = backup(allow_unmounted: true, dry_run: true).run

    assert_predicate result, :ok?
    assert result.dry_run
    assert_equal before, target_snapshot, "dry-run must not write to the target"
    refute_path_exists File.join(@target, "canonical", "corpus", "one.txt")
  end

  # -- the mount-point guard ------------------------------------------------

  def test_guard_refuses_a_same_device_target_without_override
    error = assert_raises(Nabu::Backup::Error) { backup(allow_unmounted: false, stat: boot_disk_stat).run }
    assert_match(/volume not mounted/i, error.message)
    # Nothing was written — the refusal is up front, before any rsync.
    refute_path_exists File.join(@target, "canonical")
  end

  def test_allow_unmounted_bypasses_the_guard
    assert_predicate backup(allow_unmounted: true).run, :ok?
  end

  def test_a_stubbed_mounted_volume_passes_the_guard
    # Simulate the target's volume dir being a genuine mount point: its device
    # id differs from its parent's. No override needed — the guard sees a real
    # mount. (This is how a real /Volumes/NabuBackup looks vs its /Volumes parent.)
    result = Nabu::Backup.new(config: config, target: @target, allow_unmounted: false,
                              stat: stub_stat(@target => 4242)).run
    assert_predicate result, :ok?
  end

  def test_mount_guard_reports_boot_disk_as_unmounted
    refute Nabu::Backup::MountGuard.mounted?(@target, stat: boot_disk_stat),
           "a plain dir on the boot disk is not a mounted volume"
  end

  # The pinned layouts themselves: the boot-disk stat reports one device
  # everywhere (so the guard ascends to "/"), and the mounted stub differs
  # ONLY at the named boundary — neither depends on where $TMPDIR lives.
  def test_pinned_layouts_are_independent_of_the_runner_tmp_device
    assert_equal "/", Nabu::Backup::MountGuard.mount_point(@target, boot_disk_stat)
    assert_equal File.realpath(@target),
                 Nabu::Backup::MountGuard.mount_point(File.join(@target, "nabu"), stub_stat(@target => 4242))
  end

  # -- no target ------------------------------------------------------------

  def test_missing_target_errors_loudly
    error = assert_raises(Nabu::Backup::Error) do
      Nabu::Backup.new(config: config, target: nil, allow_unmounted: true).run
    end
    assert_match(/no target/i, error.message)
  end

  def test_config_target_is_used_when_no_override
    cfg = config(backup_target: @target)
    result = Nabu::Backup.new(config: cfg, allow_unmounted: true).run
    assert_equal @target, result.target
    assert_path_exists File.join(@target, "canonical", "corpus", "one.txt")
  end

  # -- a failing section ----------------------------------------------------

  def test_one_failing_section_makes_the_run_nonzero_but_reports_honestly
    shell = FailingShell.new(fail_when: ->(argv) { argv.any? { |a| a.include?("config") } })
    result = Nabu::Backup.new(config: config, target: @target, allow_unmounted: true, shell: shell).run

    refute_predicate result, :ok?
    assert_equal %w[config], result.failed.map(&:name)
    # The other sections still ran and are reported.
    canonical = result.sections.find { |s| s.name == "canonical" }
    assert_predicate canonical, :ran?
  end

  # -- helpers --------------------------------------------------------------

  # The pinned boot device every non-overridden path reports.
  BOOT_DEV = 1
  StatStub = Struct.new(:dev)

  private

  # A Shell stand-in that fails rsync for sections matching a predicate.
  class FailingShell
    def initialize(fail_when:)
      @fail_when = fail_when
    end

    def run(*argv)
      raise Nabu::Shell::Error.new("boom", status: 23, stderr: "rsync: permission denied") if @fail_when.call(argv)

      Nabu::Shell.run(*argv)
    end
  end

  def backup(**)
    Nabu::Backup.new(config: config, target: @target, **)
  end

  def config(backup_target: nil)
    Nabu::Config.new(
      canonical_dir: File.join(@root, "canonical"),
      db_dir: File.join(@root, "db"),
      sources_path: File.join(@root, "config", "sources.yml"),
      config_path: File.join(@root, "config", "nabu.yml"),
      backup_target: backup_target
    )
  end

  # The boot-disk layout: every path on one device — the shape a target
  # under an unmounted /Volumes/<name> (a bare boot-disk dir) presents.
  def boot_disk_stat = stub_stat({})

  # A stat function that overrides .dev for named realpaths (to simulate a
  # mount boundary) and reports the pinned BOOT_DEV everywhere else — never
  # the real File.stat, whose answer depends on the runner's tmp device.
  def stub_stat(overrides)
    resolved = overrides.transform_keys { |path| File.realpath(path) }
    ->(path) { StatStub.new(resolved.fetch(File.realpath(path), BOOT_DEV)) }
  end

  def write_db_file(name, content)
    File.write(File.join(@root, "db", name), content)
  end

  def write_local_file(name, content)
    File.write(File.join(@root, "local", name), content)
  end

  def build_source_tree
    corpus = File.join(@root, "canonical", "corpus")
    FileUtils.mkdir_p(File.join(corpus, ".attic"))
    File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\n")
    File.write(File.join(corpus, "two.txt"), "Odyssey\nἄνδρα\n")
    File.write(File.join(corpus, ".attic", "gone.txt"), "Scrapped\nτις\n")

    # Derived stores under db/ — present so the tests can prove they
    # never ship; the ledger lives at its P71 home inside local/.
    db = File.join(@root, "db")
    FileUtils.mkdir_p(db)
    %w[catalog.sqlite3 fulltext.sqlite3].each do |name|
      File.write(File.join(db, name), "SQLite format 3\0#{name}")
    end
    FileUtils.mkdir_p(File.join(@root, "local"))
    write_local_file("history.sqlite3", "SQLite format 3\0history.sqlite3")

    cfg = File.join(@root, "config")
    FileUtils.mkdir_p(cfg)
    File.write(File.join(cfg, "sources.yml"), "corpus:\n  adapter: TestAdapter\n")
    File.write(File.join(cfg, "nabu.yml"), "# nabu config\n")
  end

  # Every file under the target, with content, so a dry-run's no-op is provable.
  def target_snapshot
    Dir.glob("**/*", File::FNM_DOTMATCH, base: @target)
       .reject { |rel| rel.end_with?(".", "..") }
       .map { |rel| File.join(@target, rel) }
       .select { |path| File.file?(path) }
       .to_h { |path| [path, File.read(path)] }
  end
end
