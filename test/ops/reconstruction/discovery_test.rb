# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/reconstruction/discovery"

# Finding an export on the mounted drives: one and two folder levels under
# each volume, the system volume and unreadable or hidden entries skipped
# quietly, never deeper. The volumes directory is a temp dir here.
class ReconstructionDiscoveryTest < Minitest::Test
  Discovery = Nabu::Ops::Reconstruction::Discovery

  def setup
    @tmp = Dir.mktmpdir("nabu-discovery")
    @vol = File.join(@tmp, "vol")
    FileUtils.mkdir_p(@vol)
  end

  def teardown
    FileUtils.chmod_R(0o755, @tmp)
    FileUtils.remove_entry(@tmp)
  end

  def record(dir, whole: true, scope: nil, as_of: "2026-12-10", bytes: [100, 50])
    FileUtils.mkdir_p(dir)
    trees = bytes.each_with_index.map { |b, i| { "path" => "canonical/s#{i}", "bytes" => b, "sha256" => "x" } }
    body = { "schema" => 1, "reference" => { "commit" => "abc", "as_of" => as_of }, "whole" => whole,
             "trees" => trees }
    body["scope"] = scope if scope
    File.write(File.join(dir, Discovery::RECORD), YAML.dump(body))
    dir
  end

  def discovery = Discovery.new(volume_dirs: [@vol])

  def test_finds_a_record_one_and_two_folders_down_and_at_the_top
    one = record(File.join(@vol, "Drive", "nabu-move"))
    two = record(File.join(@vol, "Other", "backups", "nabu"), whole: false, scope: "rail")
    top = record(File.join(@vol, "Bare"))

    assert_equal [top, one, two], discovery.records.map(&:dest)
    found = discovery.records.find { |row| row.dest == one }
    assert_equal ["2026-12-10", 150, true], [found.as_of, found.bytes, found.whole]
    assert_match(/\A#{Regexp.escape(one)} — 2026-12-10, 150 B of files, the whole library\z/, found.describe)
    assert_includes discovery.records.find { |row| row.dest == two }.describe, "scoped: rail"
  end

  def test_never_walks_deeper_than_two_folders
    record(File.join(@vol, "Drive", "a", "b", "c"))

    assert_empty discovery.records
  end

  def test_the_system_volume_hidden_entries_and_unreadable_folders_are_skipped_quietly
    File.symlink("/", File.join(@vol, "Macintosh HD"))
    record(File.join(@vol, "Drive", ".Trashes", "nabu"))
    locked = File.join(@vol, "Drive", "locked")
    record(File.join(locked, "nabu"))
    FileUtils.chmod(0o000, locked)
    found = record(File.join(@vol, "Drive", "nabu-move"))

    assert_equal [File.join(@vol, "Drive")], discovery.volumes
    assert_equal [found], discovery.records.map(&:dest)
  end

  def test_a_file_that_is_not_a_record_is_no_export
    FileUtils.mkdir_p(File.join(@vol, "Drive", "x"))
    File.write(File.join(@vol, "Drive", "x", Discovery::RECORD), "just: text\n")
    File.write(File.join(@vol, "Drive", Discovery::RECORD), "{ unclosed")

    assert_empty discovery.records
  end

  def test_a_scope_keeps_only_records_of_that_scope
    record(File.join(@vol, "Drive", "whole"))
    record(File.join(@vol, "Drive", "rail"), whole: false, scope: "rail,instance")
    record(File.join(@vol, "Drive", "other"), whole: false, scope: "other")
    scope = Struct.new(:text) { def to_s = text }.new("instance,rail")

    assert_equal [File.join(@vol, "Drive", "rail")], discovery.records(scope: scope).map(&:dest)
  end

  def test_the_listing_names_the_volumes_when_nothing_is_found
    FileUtils.mkdir_p(File.join(@vol, "Drive"))

    assert_equal ["  on the mounted drives: no export — looked on #{File.join(@vol, 'Drive')} (at the top of each, " \
                  "and two folder levels down)"], discovery.listing
    empty = Discovery.new(volume_dirs: [File.join(@tmp, "none")])
    assert_includes empty.listing.first, "no drive is mounted (looked in #{File.join(@tmp, 'none')})"
  end

  def test_the_volumes_directories_come_from_the_environment_or_default_to_volumes
    assert_equal ["/Volumes"], Discovery.volume_dirs(env: {})
    assert_equal ["/a", "/b"], Discovery.volume_dirs(env: { Discovery::ENV_VAR => "/a:/b" })
  end
end
