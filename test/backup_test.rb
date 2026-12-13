# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "yaml"

# `nabu backup` (P7-2). Backups run rsync through Nabu::Shell against tmp
# targets — never a real /Volumes mount, never hdiutil. The mount-point guard
# is exercised against a PINNED device layout, never the runner's: a stat
# function that puts every path on one boot device (guard trips) and one that
# adds a mount boundary at the target (guard passes). The real File.stat is
# never consulted by a guard test — a runner whose $TMPDIR sits on its own
# device (a separate tmpfs/volume) would otherwise make the tmp target look
# mounted and flip the refusal tests.
#
# Each run writes a GENERATION (target/generations/<UTC stamp>/), hard-linked
# against the previous one; the clock is injected a day apart per run so
# generation names are distinct and stable.
class BackupTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("nabu-backup-src")
    @target = Dir.mktmpdir("nabu-backup-dst")
    @clock = Time.utc(2026, 12, 13, 2, 30, 0)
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
    assert_path_exists gen(result, "canonical", "corpus", "one.txt")
    assert_path_exists gen(result, "canonical", "corpus", ".attic", "gone.txt")
    # the ledger inside local/ (P71 home) + config/ (registry).
    assert_path_exists gen(result, "local", "history.sqlite3")
    assert_path_exists gen(result, "config", "sources.yml")
    # NOTHING under db/ ships, ever (owner ruling 2026-08-16, closing the
    # convenience tier): db/ re-derives via `nabu rebuild` on
    # restore. The tier hauled 118 GB of derived db into every drill
    # workspace — the 2026-08-15 boot-disk drain.
    refute_path_exists File.join(@target, "db")
    refute_path_exists gen(result, "db")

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
    refute_path_exists File.join(@target, "generations"), "the refusal is up front, before any rsync"
  end

  # The semantic vectors are time-heavy instance data under local/ — the
  # local/ section carries them, sidecars included, with no section of
  # their own.
  def test_the_vectors_ride_inside_the_local_section
    write_local_file("vectors.sqlite3", "SQLite format 3\0vectors")
    write_local_file("vectors.sqlite3-wal", "frames")

    result = backup(allow_unmounted: true).run

    assert_predicate result, :ok?
    assert_equal "SQLite format 3\0vectors", File.read(gen(result, "local", "vectors.sqlite3"))
    assert_path_exists gen(result, "local", "vectors.sqlite3-wal")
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
    assert_path_exists gen(result, "local", "vectors.sqlite3")
    refute_path_exists gen(result, "db")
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
    refute_path_exists File.join(@target, "generations"), "the refusal is up front, before any rsync"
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
    refute_path_exists gen(result, "db", "lects.sqlite3")
    refute_includes result.sections.map(&:name), "lects"
  end

  # -- WAL sidecars (P17-7; carried by the local/ directory copy) ------------

  def test_live_wal_sidecars_ride_inside_the_local_section
    write_local_file("history.sqlite3-wal", "wal frames")
    write_local_file("history.sqlite3-shm", "shm index")

    result = backup(allow_unmounted: true).run

    assert_predicate result, :ok?
    assert_path_exists gen(result, "local", "history.sqlite3-wal")
    assert_path_exists gen(result, "local", "history.sqlite3-shm")
  end

  # Each generation is written fresh: a sidecar the source has since
  # checkpointed away is absent from the new generation (a restore would
  # otherwise replay OLD wal frames over a NEWER main file), while the
  # older generation keeps the state it was taken in.
  def test_a_checkpointed_sidecar_is_absent_from_the_next_generation
    write_local_file("history.sqlite3-wal", "old frames")
    first = backup(allow_unmounted: true).run
    assert_path_exists gen(first, "local", "history.sqlite3-wal")

    FileUtils.rm(File.join(@root, "local", "history.sqlite3-wal"))
    second = backup(allow_unmounted: true).run

    assert_predicate second, :ok?
    refute_path_exists gen(second, "local", "history.sqlite3-wal"), "a stale -wal corrupts the restore"
    assert_path_exists gen(second, "local", "history.sqlite3")
    assert_path_exists gen(first, "local", "history.sqlite3-wal"), "the earlier generation is untouched"
  end

  # -- generations (hard-linked, restorable from the previous one) ----------

  def test_each_run_writes_a_new_generation_hard_linking_unchanged_files
    first = backup(allow_unmounted: true).run
    second = backup(allow_unmounted: true).run

    assert_equal "20261213T023000Z", File.basename(first.generation)
    assert_equal "20261214T023000Z", File.basename(second.generation)
    assert_equal File.join(@target, "generations"), File.dirname(second.generation)
    assert_equal File.stat(gen(first, "canonical", "corpus", "one.txt")).ino,
                 File.stat(gen(second, "canonical", "corpus", "one.txt")).ino,
                 "an unchanged file is a hard link to the previous generation, not a second copy"
    assert_equal gen(first, "canonical"), second.sections.first.base
  end

  # The generations promise: a file deleted before the latest run is
  # restored from the previous generation.
  def test_a_file_deleted_before_the_latest_run_restores_from_the_previous_generation
    sentinel = File.join(@target, "unrelated.keep")
    File.write(sentinel, "precious")
    first = backup(allow_unmounted: true).run

    FileUtils.rm(File.join(@root, "canonical", "corpus", "two.txt"))
    second = backup(allow_unmounted: true).run

    refute_path_exists gen(second, "canonical", "corpus", "two.txt")
    restore = File.join(@root, "restored")
    FileUtils.mkdir_p(restore)
    Nabu::Shell.run("rsync", "-a", gen(first, "canonical", ""), restore)
    assert_equal "Odyssey\nἄνδρα\n", File.read(File.join(restore, "corpus", "two.txt"))
    assert_equal "precious", File.read(sentinel), "a file beside the target is never swept"
  end

  def test_a_changed_file_is_copied_fresh_and_the_old_generation_keeps_its_bytes
    first = backup(allow_unmounted: true).run
    path = File.join(@root, "canonical", "corpus", "one.txt")
    File.write(path, "Iliad, revised\n")
    File.utime(Time.now - 5, Time.now - 5, path)
    second = backup(allow_unmounted: true).run

    assert_equal "Iliad, revised\n", File.read(gen(second, "canonical", "corpus", "one.txt"))
    assert_equal "Iliad\nμῆνιν\n", File.read(gen(first, "canonical", "corpus", "one.txt"))
  end

  # The retention rule: the newest KEEP verified generations stay; older
  # verified ones and unfinished ones older than the newest verified go.
  def test_retention_keeps_the_newest_verified_generations
    runs = Array.new(4) { backup(allow_unmounted: true, keep: 2).run }
    broken = File.join(@target, "generations", "20261213T120000Z")
    FileUtils.mkdir_p(File.join(broken, "canonical"))
    last = backup(allow_unmounted: true, keep: 2).run

    kept = Dir.children(File.join(@target, "generations")).sort
    assert_equal [File.basename(runs.last.generation), File.basename(last.generation)], kept
    assert_includes last.pruned, File.basename(runs[2].generation)
    refute_path_exists runs.first.generation, "pruned by an earlier run already"
    assert_includes last.pruned, "20261213T120000Z", "an unfinished generation older than the newest verified goes"
  end

  def test_an_unverified_run_prunes_nothing
    backup(allow_unmounted: true, keep: 1).run
    shell = FailingShell.new(fail_when: ->(argv) { argv.any? { |a| a.include?("config") } })
    result = backup(allow_unmounted: true, keep: 1, shell: shell).run

    refute_predicate result, :ok?
    assert_empty result.pruned
    assert_equal 2, Dir.children(File.join(@target, "generations")).size
  end

  # A target holding the old single-copy layout (target/canonical, …):
  # the first generation hard-links against it, so moving to generations
  # costs no second copy; the old copy is left where it is.
  def test_the_old_flat_layout_is_the_first_generations_base
    Nabu::Shell.run("rsync", "-a", File.join(@root, "canonical", ""), File.join(@target, "canonical"))
    result = backup(allow_unmounted: true).run

    assert_equal File.join(@target, "canonical"), result.sections.first.base
    assert_equal File.stat(File.join(@target, "canonical", "corpus", "one.txt")).ino,
                 File.stat(gen(result, "canonical", "corpus", "one.txt")).ino
    assert_path_exists File.join(@target, "canonical", "corpus", "one.txt")
  end

  # -- verification ---------------------------------------------------------

  def test_the_copy_is_verified_against_the_live_tree
    result = backup(allow_unmounted: true).run
    assert_predicate result, :verified?
    marker = YAML.safe_load_file(File.join(result.generation, Nabu::Backup::Generations::MARKER))
    assert marker["verified"]
    assert_equal 3, marker.dig("sections", "canonical", "files")
  end

  def test_a_copy_missing_a_file_fails_verification
    result = backup(allow_unmounted: true, shell: DroppingShell.new(drop: "two.txt")).run

    refute_predicate result, :verified?
    refute_predicate result, :ok?
    canonical = result.checks.fetch("canonical")
    assert_equal 1, canonical.mismatch_count
    assert_includes canonical.mismatches, "corpus/two.txt"
  end

  def test_a_file_changed_after_the_copy_began_is_counted_never_failed
    shell = TouchingShell.new(path: File.join(@root, "canonical", "corpus", "one.txt"))
    result = backup(allow_unmounted: true, shell: shell).run

    assert_predicate result, :verified?
    assert_equal 1, result.checks.fetch("canonical").changed
  end

  # -- the ledger record ----------------------------------------------------

  def test_every_run_is_recorded_in_the_ledger
    ledger = ledger_db
    result = backup(allow_unmounted: true, ledger: ledger).run

    row = ledger[:backup_runs].first
    assert_equal "volume", row[:kind]
    assert_equal @target, row[:target]
    assert_equal File.basename(result.generation), row[:generation]
    assert_equal "succeeded", row[:status]
    assert row[:verified]
    assert_equal result.bytes, row[:bytes]
    assert_equal %w[canonical config local docs], JSON.parse(row[:sections]).keys
    assert_includes JSON.parse(row[:homes]).map { |home| home["name"] }, "the history ledger"
  end

  def test_a_refused_run_is_recorded_with_its_reason
    ledger = ledger_db
    assert_raises(Nabu::Backup::Error) { backup(allow_unmounted: false, stat: boot_disk_stat, ledger: ledger).run }

    row = ledger[:backup_runs].first
    assert_equal "refused", row[:status]
    assert_match(/volume not mounted/, row[:notes])
  end

  def test_a_dry_run_records_nothing
    ledger = ledger_db
    backup(allow_unmounted: true, dry_run: true, ledger: ledger).run
    assert_equal 0, ledger[:backup_runs].count
  end

  # -- the space preflight ---------------------------------------------------

  def test_a_target_without_room_for_the_new_bytes_is_refused_before_copying
    ledger = ledger_db
    error = assert_raises(Nabu::Backup::Error) do
      backup(allow_unmounted: true, ledger: ledger, free_bytes: ->(_) { 10 }).run
    end
    assert_match(/needs ≈ .* free/, error.message)
    refute_path_exists File.join(@target, "generations")
    assert_equal "refused", ledger[:backup_runs].first[:status]
  end

  def test_a_second_generation_needs_only_what_changed
    first = backup(allow_unmounted: true).run
    second = backup(allow_unmounted: true, dry_run: true).run
    assert_operator first.need, :positive?
    assert_equal 0, second.need, "nothing changed: every file links to the previous generation"
  end

  # -- the instance homes (the non-derivable shelves under local/) ---------

  def test_every_present_instance_home_rides_in_the_generation
    write_local_file("vectors.sqlite3", "SQLite format 3\0vectors")
    write_local_file("mined-links.sqlite3", "SQLite format 3\0mined")
    %w[local-language local-library local-source local-notes local-lemmas local-place].each do |slug|
      FileUtils.mkdir_p(File.join(@root, "local", "shelves", slug))
      File.write(File.join(@root, "local", "shelves", slug, "record.yml"), "slug: #{slug}\n")
    end
    result = backup(allow_unmounted: true).run

    names = result.homes.map(&:name)
    ["the history ledger", "the semantic vectors", "the mined link layers", "the language shelf",
     "the library shelf", "the source shelf", "the notes shelf", "the lemma shelf", "the place shelf",
     "the instance config"].each { |name| assert_includes names, name }
    present = result.homes.select(&:present)
    assert_operator present.size, :>=, 9
    present.each do |home|
      relative = home.path.delete_prefix("#{File.join(@root, 'local')}/")
      assert_path_exists gen(result, "local", relative), "#{home.name} rides in the copy"
    end
  end

  # -- progress --------------------------------------------------------------

  def test_the_measure_the_copy_and_the_check_report_progress
    progress = RecordingProgress.new
    backup(allow_unmounted: true, progress: progress).run
    assert_equal %w[measure copy verify], progress.phases
    assert_operator progress.bytes, :positive?
  end

  # -- the library root -----------------------------------------------------

  def test_a_target_inside_the_library_is_refused
    error = assert_raises(Nabu::Backup::Error) do
      Nabu::Backup.new(config: config, target: File.join(@root, "local", "backup"), allow_unmounted: true).run
    end
    assert_match(/inside the library/, error.message)
  end

  # -- dry-run --------------------------------------------------------------

  def test_dry_run_changes_nothing
    before = target_snapshot

    result = backup(allow_unmounted: true, dry_run: true).run

    assert_predicate result, :ok?
    assert result.dry_run
    assert_equal before, target_snapshot, "dry-run must not write to the target"
    refute_path_exists File.join(@target, "generations")
    assert_predicate result.need, :positive?, "the plan prices the new generation"
  end

  # -- the mount-point guard ------------------------------------------------

  def test_guard_refuses_a_same_device_target_without_override
    error = assert_raises(Nabu::Backup::Error) { backup(allow_unmounted: false, stat: boot_disk_stat).run }
    assert_match(/volume not mounted/i, error.message)
    # Nothing was written — the refusal is up front, before any rsync.
    refute_path_exists File.join(@target, "generations")
  end

  def test_allow_unmounted_bypasses_the_guard
    assert_predicate backup(allow_unmounted: true).run, :ok?
  end

  def test_a_stubbed_mounted_volume_passes_the_guard
    # Simulate the target's volume dir being a genuine mount point: its device
    # id differs from its parent's. No override needed — the guard sees a real
    # mount. (This is how a real /Volumes/NabuBackup looks vs its /Volumes parent.)
    result = backup(allow_unmounted: false, stat: stub_stat(@target => 4242)).run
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
    assert_path_exists gen(result, "canonical", "corpus", "one.txt")
  end

  # -- a failing section ----------------------------------------------------

  def test_one_failing_section_makes_the_run_nonzero_but_reports_honestly
    shell = FailingShell.new(fail_when: ->(argv) { argv.any? { |a| a.include?("config") } })
    result = backup(allow_unmounted: true, shell: shell).run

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

    def stream(*argv, &)
      raise Nabu::Shell::Error.new("boom", status: 23, stderr: "rsync: permission denied") if @fail_when.call(argv)

      Nabu::Shell.stream(*argv, &)
    end
  end

  # rsync that leaves one named file out of the copy (a short copy the
  # verification must catch).
  class DroppingShell
    def initialize(drop:)
      @drop = drop
    end

    def stream(*argv, &) = Nabu::Shell.stream(*argv[0..-3], "--exclude", @drop, *argv[-2..], &)
  end

  # rsync that touches a source file as the copy runs (a live writer).
  class TouchingShell
    def initialize(path:)
      @path = path
    end

    def stream(*argv, &)
      result = Nabu::Shell.stream(*argv, &)
      File.utime(Time.now + 2, Time.now + 2, @path) if argv.last.include?("canonical")
      result
    end
  end

  # A ByteProgress stand-in that records the phases and the bytes reported.
  class RecordingProgress < Nabu::ByteProgress::Null
    attr_reader :phases, :bytes

    def initialize
      super
      @phases = []
      @bytes = 0
    end

    def phase(name, **) = @phases << name
    def add(bytes) = @bytes += bytes
  end

  # Each run a day after the last (distinct generation names).
  def backup(**)
    clock = @clock
    @clock += 86_400
    Nabu::Backup.new(config: config, target: @target, now: -> { clock }, **)
  end

  # A path inside the run's generation.
  def gen(result, *parts) = File.join(result.generation, *parts)

  def ledger_db
    db = Nabu::Store::Ledger.connect("sqlite::memory:")
    Nabu::Store::Ledger.migrate!(db)
    db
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

  # Source files are dated a minute back: the verification checks every
  # file older than the copy's start (a file touched since is counted as
  # changed during the copy, never failed).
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
