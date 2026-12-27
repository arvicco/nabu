# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/saved_set_shelf"

# The one write gateway of the reader's saved result sets: a file per name
# under local/saved-sets/ (never db/), read back whole, listed by name; the
# scenario runner points it at a directory of its own through the
# environment.
class SavedSetShelfTest < Minitest::Test
  Record = Nabu::Query::SavedSet::Record

  def record(name)
    Record.new(name: name, command: "search", arguments: ["Gallia est"], options: { "limit" => 5 },
               command_line: 'nabu search "Gallia est" --limit 5', saved_on: "2026-12-27", nabu_version: "1.0",
               state_id: "0123456789abcdef", state_since: "2026-12-20", total: 1, addresses: ["urn:a:1"])
  end

  def config(root)
    Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                     local_dir: File.join(root, "local"), sources_path: File.join(root, "sources.yml"),
                     config_path: File.join(root, "config", "nabu.yml"))
  end

  def without_env
    saved = ENV.delete(Nabu::SavedSetShelf::DIR_ENV)
    yield
  ensure
    ENV[Nabu::SavedSetShelf::DIR_ENV] = saved if saved
  end

  def test_the_home_is_local_saved_sets_never_db
    Dir.mktmpdir do |root|
      without_env do
        dir = Nabu::SavedSetShelf.dir(config(root))
        assert_equal File.join(root, "local", "saved-sets"), dir
        refute dir.start_with?(File.join(root, "db"))
      end
    end
  end

  def test_the_environment_points_the_gateway_elsewhere
    Dir.mktmpdir do |root|
      ENV[Nabu::SavedSetShelf::DIR_ENV] = File.join(root, "elsewhere")
      assert_equal File.join(root, "elsewhere"), Nabu::SavedSetShelf.dir(config(root))
    ensure
      ENV.delete(Nabu::SavedSetShelf::DIR_ENV)
    end
  end

  def test_a_record_is_written_read_back_and_listed
    Dir.mktmpdir do |dir|
      shelf = Nabu::SavedSetShelf.new(dir: File.join(dir, "sets"))
      assert_empty shelf.list
      path = shelf.write(record("gallia"))
      assert_equal File.join(dir, "sets", "gallia.yml"), path
      shelf.write(record("alpha"))
      assert_equal record("gallia"), shelf.read("gallia")
      assert_equal %w[alpha gallia], shelf.list.map(&:name)
      assert_nil shelf.read("absent")
      assert_empty Dir.glob(File.join(dir, "sets", "*.tmp")), "no temporary file left behind"
    end
  end

  def test_a_name_must_be_a_plain_file_stem
    Dir.mktmpdir do |dir|
      shelf = Nabu::SavedSetShelf.new(dir: dir)
      ["../escape", "a/b", "", ".hidden", "x" * 80].each do |name|
        assert_raises(Nabu::SavedSetShelf::Error, name) { shelf.write(record(name)) }
        assert_raises(Nabu::SavedSetShelf::Error, name) { Nabu::SavedSetShelf.check_name!(name) }
      end
      Nabu::SavedSetShelf.check_name!("x1-gallia")
    end
  end

  def test_a_file_that_is_not_a_saved_set_is_refused_not_misread
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "broken.yml"), "- just a list\n")
      assert_raises(Nabu::SavedSetShelf::Error) { Nabu::SavedSetShelf.new(dir: dir).read("broken") }
    end
  end
end
