# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# The semantic-vector store's home is local/ (the cost law): a box still
# holding db/vectors.sqlite3 has it renamed home on first use, with its
# sidecars; a held file keeps serving from the old place, loudly; both
# copies present is a refusal.
class VectorsHomeTest < Minitest::Test
  HOME = Nabu::VectorsHome
  NOBODY = ->(_paths) { [] }

  def setup
    @root = Dir.mktmpdir("nabu-vectors-home")
    @db = File.join(@root, "db")
    @local = File.join(@root, "local")
    FileUtils.mkdir_p([@db, @local])
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_nothing_at_the_old_place_is_the_home_and_prints_nothing
    out = StringIO.new
    assert_equal File.join(@local, "vectors.sqlite3"), settle(out: out)
    assert_empty out.string
  end

  def test_the_old_store_moves_home_with_its_sidecars_in_one_line
    plant(@db, "", "main")
    plant(@db, "-wal", "frames")
    plant(@db, "-shm", "index")
    inode = File.stat(File.join(@db, "vectors.sqlite3")).ino
    out = StringIO.new

    assert_equal File.join(@local, "vectors.sqlite3"), settle(out: out)

    %w[vectors.sqlite3 vectors.sqlite3-wal vectors.sqlite3-shm].each do |name|
      refute_path_exists File.join(@db, name)
      assert_path_exists File.join(@local, name)
    end
    assert_equal "frames", File.read(File.join(@local, "vectors.sqlite3-wal"))
    assert_equal inode, File.stat(File.join(@local, "vectors.sqlite3")).ino, "a rename, never a copy"
    assert_equal 1, out.string.lines.size
    assert_match(%r{moved the semantic vectors store .*db/vectors\.sqlite3 -> .*local/vectors\.sqlite3 with },
                 out.string)
    assert_match(/vectors\.sqlite3-wal, vectors\.sqlite3-shm/, out.string)
  end

  def test_a_second_use_is_a_quiet_no_op
    plant(@db, "", "main")
    settle(out: StringIO.new)
    out = StringIO.new
    assert_equal File.join(@local, "vectors.sqlite3"), settle(out: out)
    assert_empty out.string
    assert_equal "main", File.read(File.join(@local, "vectors.sqlite3"))
  end

  # An embed run still writing the old file (or any reader holding it):
  # nothing moves, the old file keeps serving — never a silent "no
  # vectors" — and the line says what finishes the move.
  def test_a_held_store_stays_and_keeps_serving_loudly
    plant(@db, "", "main")
    plant(@db, "-wal", "frames")
    held = ->(paths) { [[4242, "ruby", paths.first]] }
    out = StringIO.new

    assert_equal File.join(@db, "vectors.sqlite3"), settle(out: out, holders: held)

    assert_path_exists File.join(@db, "vectors.sqlite3")
    assert_path_exists File.join(@db, "vectors.sqlite3-wal")
    refute_path_exists File.join(@local, "vectors.sqlite3")
    assert_match(/pid 4242 \(ruby\)/, out.string)
    assert_match(/migrate-local/, out.string)
  end

  def test_the_holder_probe_is_asked_about_the_file_and_its_sidecars
    plant(@db, "", "main")
    plant(@db, "-wal", "frames")
    asked = nil
    settle(out: StringIO.new, holders: lambda { |paths|
      asked = paths
      []
    })
    assert_equal [File.join(@db, "vectors.sqlite3"), File.join(@db, "vectors.sqlite3-wal")], asked
  end

  def test_both_copies_present_refuse_loudly_naming_both
    plant(@db, "", "old")
    plant(@local, "", "new")
    error = assert_raises(Nabu::VectorsHome::Conflict) { settle(out: StringIO.new) }
    assert_includes error.message, File.join(@db, "vectors.sqlite3")
    assert_includes error.message, File.join(@local, "vectors.sqlite3")
    assert_equal "old", File.read(File.join(@db, "vectors.sqlite3")), "nothing touched"
    assert_equal "new", File.read(File.join(@local, "vectors.sqlite3"))
  end

  # A sidecar already at home with no main file there would be replayed
  # over the moved main file — never guessed at.
  def test_a_stray_sidecar_at_home_is_a_conflict_too
    plant(@db, "", "old")
    plant(@local, "-wal", "stray frames")
    outcome = HOME.relocate(db_dir: @db, local_dir: @local, holders: NOBODY)
    assert_equal :conflict, outcome.status
    assert_path_exists File.join(@db, "vectors.sqlite3")
  end

  def test_relocate_reports_without_raising_for_migrate_local
    plant(@db, "", "old")
    plant(@local, "", "new")
    assert_equal :conflict, HOME.relocate(db_dir: @db, local_dir: @local, holders: NOBODY).status
  end

  def test_a_missing_local_dir_is_created
    FileUtils.rm_rf(@local)
    plant(@db, "", "main")
    assert_equal File.join(@local, "vectors.sqlite3"), settle(out: StringIO.new)
    assert_path_exists File.join(@local, "vectors.sqlite3")
  end

  # A long-lived reader (the `nabu mcp` server's vectors slot) started
  # while the store sat at its old db/ place follows it home: the path is
  # resolved at every use, so the next semantic query after the move opens
  # local/vectors.sqlite3 — no restart.
  def test_a_long_lived_reader_follows_the_store_home
    legacy = File.join(@db, "vectors.sqlite3")
    home = File.join(@local, "vectors.sqlite3")
    write_row(legacy, "urn:a")
    reader = HOME.opener(db_dir: @db, local_dir: @local)

    before = reader.call
    assert_equal 1, before[:vectors].count

    HOME.relocate(db_dir: @db, local_dir: @local, holders: NOBODY)
    refute_path_exists legacy
    write_row(home, "urn:b")

    after = reader.call
    refute_same before, after, "a moved store reopens at its new place"
    assert_equal home, after.opts[:database]
    assert_equal %w[urn:a urn:b], after[:vectors].order(:urn).select_map(:urn)
  ensure
    after&.disconnect
  end

  def test_the_reader_resolves_nothing_before_any_store_exists
    assert_nil HOME.opener(db_dir: @db, local_dir: @local).call
  end

  private

  def write_row(path, urn)
    db = Sequel.sqlite(path)
    db.create_table?(:vectors) { String :urn }
    db[:vectors].insert(urn: urn)
  ensure
    db&.disconnect
  end

  def settle(out:, holders: NOBODY)
    HOME.settle!(db_dir: @db, local_dir: @local, out: out, holders: holders)
  end

  def plant(dir, suffix, content)
    File.write(File.join(dir, "vectors.sqlite3#{suffix}"), content)
  end
end
