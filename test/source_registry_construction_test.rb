# frozen_string_literal: true

require "test_helper"

# Every source in the shipped registry constructs its adapter from its
# own configuration — the seam sync, rebuild and verify all go through
# (SourceRegistry::Entry#build_adapter). Construction only: nothing is
# fetched or parsed. An adapter's own tests build it with Adapter.new, so
# a registry flag its initializer does not accept (a `translations: true`
# on an adapter that holds its translations unconditionally) passes
# those tests and only fails at the first live sync.
class SourceRegistryConstructionTest < Minitest::Test
  def test_every_shipped_source_builds_its_adapter_from_its_row
    registry = Nabu::SourceRegistry.load(Nabu::Config.load.sources_path)
    failures = []
    registry.each_source do |entry|
      entry.build_adapter
    rescue Nabu::Error => e
      failures << "#{entry.slug}: #{e.message}"
    end
    assert_empty failures, "sources whose registry row does not construct their adapter:\n#{failures.join("\n")}"
  end
end
