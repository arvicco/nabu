# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Ops::RebuildEntry — the one entry a full rebuild is built and closed
# through, shared by `nabu rebuild` and the restore drill: the rebuilder
# takes the box's parse-worker setting unless told otherwise, and the
# close records the citable library state in the ledger.
class RebuildEntryTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("nabu-rebuild-entry")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def config(parse_workers: nil)
    Nabu::Config.new(canonical_dir: File.join(@root, "canonical"), db_dir: File.join(@root, "db"),
                     local_dir: File.join(@root, "local"), sources_path: File.join(@root, "config", "sources"),
                     config_path: File.join(@root, "config", "nabu.yml"), parse_workers: parse_workers)
  end

  def registry = Nabu::SourceRegistry.new([])

  def test_the_rebuilder_takes_the_setting_unless_told_otherwise
    from_setting = Nabu::Ops::RebuildEntry.rebuilder(config: config(parse_workers: 3), registry: registry)
    assert_instance_of Nabu::Rebuild, from_setting
    assert_equal 3, from_setting.instance_variable_get(:@parse_workers)
    told = Nabu::Ops::RebuildEntry.rebuilder(config: config(parse_workers: 3), registry: registry, parse_workers: 1)
    assert_equal 1, told.instance_variable_get(:@parse_workers)
  end

  def test_record_state_writes_the_library_state_to_the_ledger
    Nabu::Ops::RebuildEntry.rebuilder(config: config, registry: registry).run
    state = Nabu::Ops::RebuildEntry.record_state!(config: config, trigger: "rebuild")
    refute_nil state
    ledger = Nabu::Store::Ledger.connect(config.history_path)
    assert_equal [[state.id, "rebuild"]], ledger[:library_states].select_map(%i[state_id trigger])
  ensure
    ledger&.disconnect
  end
end
