# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/reconstruction/destination"

# The export's destination is judged before anything is sized or copied:
# a drive that is not plugged in, a path that cannot be created and a
# volume without room each cost one plain line. Temp directories only.
class ReconstructionDestinationTest < Minitest::Test
  Destination = Nabu::Ops::Reconstruction::Destination
  GIB = 1024**3

  def setup
    @tmp = Dir.mktmpdir("nabu-destination")
    @volumes = File.join(@tmp, "Volumes")
    FileUtils.mkdir_p(File.join(@volumes, "Sandisk"))
    FileUtils.mkdir_p(File.join(@volumes, "Macintosh HD"))
  end

  def teardown
    FileUtils.chmod_R(0o755, @tmp)
    FileUtils.remove_entry(@tmp)
  end

  def destination(path, **)
    Destination.new(path, volumes_dir: @volumes, **)
  end

  def test_a_new_folder_on_a_mounted_volume_passes
    assert_nil destination(File.join(@volumes, "Sandisk", "nabu-move")).check_path!
  end

  def test_an_unmounted_volume_is_refused_naming_the_mounted_ones
    error = assert_raises(Destination::Refused) { destination(File.join(@volumes, "NAME", "nabu-move")).check_path! }

    assert_includes error.message, "no volume is mounted at #{File.join(@volumes, 'NAME')}"
    assert_includes error.message, "mounted now: Macintosh HD, Sandisk"
  end

  def test_a_folder_that_cannot_be_created_is_refused_naming_the_unwritable_ancestor
    locked = File.join(@tmp, "locked")
    FileUtils.mkdir_p(locked)
    FileUtils.chmod(0o555, locked)

    error = assert_raises(Destination::Refused) { destination(File.join(locked, "a", "b")).check_path! }

    assert_includes error.message, "cannot be created: #{locked} is not writable"
  end

  def test_a_file_is_refused
    file = File.join(@tmp, "file")
    File.write(file, "x")

    error = assert_raises(Destination::Refused) { destination(file).check_path! }

    assert_includes error.message, "is a file"
  end

  def test_room_for_the_set_passes
    dest = destination(File.join(@tmp, "drive"), free: ->(_) { 300 * GIB })

    assert_nil dest.check_space!(207 * GIB)
  end

  def test_too_little_room_is_refused_with_the_three_figures
    dest = destination(File.join(@tmp, "drive"), free: ->(_) { 120 * GIB })

    error = assert_raises(Destination::Refused) { dest.check_space!(207 * GIB) }

    assert_includes error.message, "has 120.0 GiB free; the set is 207.0 GiB — 87.0 GiB short"
  end

  def test_what_the_destination_already_holds_counts_toward_the_set
    path = File.join(@tmp, "drive")
    FileUtils.mkdir_p(path)
    dest = destination(path, free: ->(_) { 10 * GIB }, used: ->(_) { 200 * GIB })

    assert_nil dest.check_space!(207 * GIB), "a re-run needs only what the copy lacks"

    tight = destination(path, free: ->(_) { 5 * GIB }, used: ->(_) { 200 * GIB })
    error = assert_raises(Destination::Refused) { tight.check_space!(207 * GIB) }

    assert_includes error.message, "(200.0 GiB of it already there) — 2.0 GiB short"
  end

  def test_an_unsized_set_checks_no_space
    dest = destination(File.join(@tmp, "drive"), free: ->(_) { raise "never asked" })

    assert_nil dest.check_space!(nil)
  end

  def test_the_real_volume_answers_free_space
    dest = Destination.new(File.join(@tmp, "drive"))

    assert_nil dest.check_space!(1)
    assert_raises(Destination::Refused) { dest.check_space!(1024**6) }
  end
end
