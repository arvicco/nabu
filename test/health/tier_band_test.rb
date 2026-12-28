# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The tier invariant (architecture §5, "Index tiers"): the declared tier
# against the language curve's measured date bands. A print source under
# the 90% line, a core source over it whose reason names no exemption, and
# a "modern" reason whose source is not mostly from 1800 on are findings;
# a declaration the curve agrees with is silent.
class TierBandTest < Minitest::Test
  include StoreTestDB

  def setup
    @db = store_test_db
  end

  def test_a_print_source_under_the_line_is_named_with_its_share
    seed("hr-wikisource", { 14 => 214, 16 => 500, 17 => 286 })
    finding = only_finding(row("hr-wikisource", "print", "early-modern print: Croatian prints"))
    assert_equal :tier_band, finding.kind
    assert_predicate finding, :soft?
    assert_match(/hr-wikisource/, finding.message)
    assert_match(/78\.6% of its dated passages/, finding.message)
    assert_match(/printed books of 1500–1800/, finding.message)
  end

  def test_a_core_source_over_the_line_without_an_exemption_is_named
    seed("broadsides", { 16 => 950, 15 => 50 })
    finding = only_finding(row("broadsides", "core", "date line: measured long ago"))
    assert_match(/broadsides/, finding.message)
    assert_match(/95\.0%/, finding.message)
    assert_match(/names no exemption/, finding.message)
  end

  def test_an_exempt_core_source_over_the_line_is_silent
    seed("registers", { 17 => 1_000 })
    assert_empty findings(row("registers", "core", "record: state registers"))
  end

  def test_a_modern_reason_needs_its_mass_from_the_nineteenth_century
    seed("pamphlets", { 17 => 900, 19 => 100 })
    finding = only_finding(row("pamphlets", "core", "modern: nineteenth-century print"))
    assert_match(/10\.0% of its dated passages are from 1800 on/, finding.message)
    seed("novels", { 17 => 100, 19 => 900 })
    assert_empty findings(row("novels", "core", "modern: novels"))
  end

  def test_agreeing_declarations_undated_rows_and_undeclared_rows_are_silent
    seed("tablets", { -20 => 1_000 })
    seed("eebo", { 16 => 990, 15 => 10 })
    seed("lexicon", { 17 => 1_000 })
    @db[:language_curve].insert(language: "grc", century: nil, basis: nil, source_id: source_id("undated"),
                                documents: 1, passages: 500)
    registry = registry_of(row("tablets", "core", "date line: ancient"),
                           row("eebo", "print", "early-modern print: the books"),
                           row("undated", "core", "undated: nothing dated"),
                           "lexicon:\n  adapter: Nabu::Adapters::Perseus\n")
    assert_empty Nabu::Health::TierBand.new(registry: registry, catalog: @db).findings
  end

  def test_no_curve_table_means_no_finding
    db = Sequel.sqlite
    registry = registry_of(row("eebo", "print", "early-modern print: x"))
    assert_empty Nabu::Health::TierBand.new(registry: registry, catalog: db).findings
    assert_empty Nabu::Health::TierBand.new(registry: registry, catalog: nil).findings
  end

  private

  def source_id(slug)
    @db[:sources].where(slug: slug).get(:id) ||
      @db[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open",
                           enabled: true)
  end

  def seed(slug, centuries)
    id = source_id(slug)
    centuries.each do |century, passages|
      @db[:language_curve].insert(language: "la", century: century, basis: "artifact", source_id: id,
                                  documents: 1, passages: passages)
    end
  end

  def row(slug, tier, reason)
    "#{slug}:\n  adapter: Nabu::Adapters::Perseus\n  tier: #{tier}\n  tier_reason: #{reason.inspect}\n"
  end

  def registry_of(*rows)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sources.yml")
      File.write(path, rows.join)
      return Nabu::SourceRegistry.load(path)
    end
  end

  def findings(*rows)
    Nabu::Health::TierBand.new(registry: registry_of(*rows), catalog: @db).findings
  end

  def only_finding(*rows)
    found = findings(*rows)
    assert_equal 1, found.size, found.map(&:message).inspect
    found.first
  end
end
