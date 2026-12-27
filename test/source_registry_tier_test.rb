# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The index tier on the source registry (architecture §5, "Index tiers"):
# `tier: core|print` travels with a `tier_reason:` whose opening ground
# argues for the same tier. Absent both = the default core.
class SourceRegistryTierTest < Minitest::Test
  def test_absent_tier_reads_core_with_no_reason
    entry = load_registry(<<~YAML)["plain"]
      plain:
        adapter: Nabu::Adapters::Perseus
    YAML
    assert_equal "core", entry.tier
    assert_nil entry.tier_reason
    assert_nil entry.tier_ground
    refute_predicate entry, :print_tier?
  end

  def test_declared_print_tier_carries_its_reason_and_ground
    entry = load_registry(<<~YAML)["books"]
      books:
        adapter: Nabu::Adapters::Perseus
        tier: print
        tier_reason: "early-modern print: imprints of 1500–1800 held as the books"
    YAML
    assert_equal "print", entry.tier
    assert_predicate entry, :print_tier?
    assert_equal "early-modern print", entry.tier_ground
    assert_match(/imprints of 1500/, entry.tier_reason)
  end

  def test_unknown_tier_is_refused_naming_the_set
    error = assert_raises(Nabu::ValidationError) { load_registry(row("tier: modern", "modern: x")) }
    assert_match(/"books": tier must be one of core, print/, error.message)
  end

  def test_tier_without_a_reason_is_refused
    error = assert_raises(Nabu::ValidationError) { load_registry(row("tier: print", nil)) }
    assert_match(/needs a tier_reason/, error.message)
  end

  def test_reason_without_a_tier_is_refused
    yaml = <<~YAML
      books:
        adapter: Nabu::Adapters::Perseus
        tier_reason: "record: letters"
    YAML
    error = assert_raises(Nabu::ValidationError) { load_registry(yaml) }
    assert_match(/tier must be one of/, error.message)
  end

  def test_reason_must_open_with_a_known_ground
    error = assert_raises(Nabu::ValidationError) { load_registry(row("tier: core", "because I said so")) }
    assert_match(/tier_reason must open with one of/, error.message)
  end

  def test_ground_must_argue_for_the_declared_tier
    error = assert_raises(Nabu::ValidationError) { load_registry(row("tier: print", "record: registers")) }
    assert_match(/ground "record" argues for tier core/, error.message)
    error = assert_raises(Nabu::ValidationError) { load_registry(row("tier: core", "early-modern print: x")) }
    assert_match(/argues for tier print/, error.message)
  end

  def test_in_tier_narrows_the_registry_and_refuses_an_unknown_tier
    registry = load_registry(<<~YAML)
      books:
        adapter: Nabu::Adapters::Perseus
        tier: print
        tier_reason: "early-modern print: the books"
      tablets:
        adapter: Nabu::Adapters::Perseus
        tier: core
        tier_reason: "date line: all before 1500"
      lexicon:
        adapter: Nabu::Adapters::Perseus
    YAML
    assert_equal %w[books], registry.in_tier("print").slugs
    assert_equal %w[tablets lexicon], registry.in_tier("core").slugs
    assert_equal %w[books], registry.tier_slugs("print")
    assert_raises(Nabu::ValidationError) { registry.in_tier("all") }
  end

  private

  def row(tier_line, reason)
    lines = ["books:", "  adapter: Nabu::Adapters::Perseus", "  #{tier_line}"]
    lines << "  tier_reason: #{reason.inspect}" if reason
    "#{lines.join("\n")}\n"
  end

  def load_registry(yaml)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sources.yml")
      File.write(path, yaml)
      return Nabu::SourceRegistry.load(path)
    end
  end
end
