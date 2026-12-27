# frozen_string_literal: true

require "test_helper"
require "nabu/ops/plan_budget"

# The time budgets as structure (config/plan_budgets.yml): every reader
# surface, run on the shared fixture library (test/support/plan_library.rb)
# and on the same library enlarged four-fold, with every SQL statement
# captured and its plan read. A probe fails on an undeclared full scan of
# a large table, on a statement that runs more often on the larger
# library (a query per row), or on a plan that reaches its tables another
# way there. Nothing is timed, so a loaded machine cannot make it flake.
class PlanBudgetsTest < Minitest::Test
  BUDGET = Nabu::Ops::PlanBudget.load

  # A new reader command without an entry fails here, so the check cannot
  # lapse; an entry naming no surface is stale.
  def test_every_reader_surface_has_an_entry
    assert_empty BUDGET.missing_surfaces, "reader surfaces with no entry in config/plan_budgets.yml"
    assert_empty BUDGET.unknown_surfaces, "entries in config/plan_budgets.yml naming no reader surface"
    BUDGET.surfaces.each do |name, entry|
      refute_empty Array(entry["probes"]), "#{name}: no probe"
    end
    bare = Nabu::Ops::PlanBudget.new("large_tables" => [], "surfaces" => { "gone" => { "probes" => [] } })
    assert_includes bare.missing_surfaces, "search", "a surface without an entry is named"
    assert_equal %w[gone], bare.unknown_surfaces
  end

  # Every declared exception says why; the fault ones are marked to mend.
  def test_every_exception_carries_its_reason
    BUDGET.surfaces.each do |name, entry|
      %w[scans per_row plan_flips].each do |kind|
        Array(entry[kind]).each do |row|
          refute_empty row["reason"].to_s.strip, "#{name} #{kind} #{row.inspect}: no reason"
          assert_includes [nil, true], row["mend"], "#{name} #{kind}: mend is true or absent"
          assert_includes [nil, true], row["live_only"], "#{name} #{kind}: live_only is true or absent"
        end
      end
    end
  end

  # A declared exception the probes no longer need is stale: the list
  # stays short only if it shrinks when a fault is mended. A scan seen
  # only on the live library is re-read there (`rake plans:live`).
  def test_no_declared_exception_is_stale
    BUDGET.surfaces.each do |name, entry|
      runs = BUDGET.probes.select { |probe| probe.surface == name }
                          .flat_map { |probe| [probe_run(probe, 1), probe_run(probe, 4)] }
      statements = runs.flat_map(&:statements)
      Array(entry["scans"]).reject { |row| row["live_only"] }.each do |row|
        assert(statements.any? { |s| Nabu::Ops::PlanCensus.full_scans(s).include?(row["table"]) },
               "#{name}: the declared scan of #{row['table']} no longer happens — remove it")
      end
      (Array(entry["per_row"]) + Array(entry["plan_flips"])).each do |row|
        assert(statements.any? { |s| Nabu::Ops::PlanCensus.shape(s)[1].include?(row["match"]) },
               "#{name}: no statement matches the declared #{row['match'].inspect} — remove it")
      end
    end
  end

  BUDGET.probes.each_with_index do |probe, index|
    define_method("test_plan_#{index.to_s.rjust(2, '0')}_#{probe.label.gsub(/[^\p{L}\p{N}]+/, '_')}") do
      small = probe_run(probe, 1)
      large = probe_run(probe, 4)
      findings = BUDGET.check(probe, small, large)
      assert_empty findings.map(&:to_s), "plan budget of `nabu #{probe.label}`"
      assert_nil small.error
    end
  end

  private

  # Probe runs memoized per process: the stale-exception check reads the
  # same runs the probe tests made.
  @runs = {}
  class << self
    attr_reader :runs
  end

  def probe_run(probe, scale)
    self.class.runs[[probe.argv, scale]] ||= with_config(PlanLibrary.config(scale: scale)) do
      Nabu::Ops::PlanCensus.run(probe.argv, cli: Nabu::CLI)
    end
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end
end
