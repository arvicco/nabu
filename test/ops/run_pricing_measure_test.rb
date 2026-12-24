# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/run_pricing"

# The pricing measurement (Nabu::Ops::RunPricing::Measure): discover a
# fetched tree, then parse documents spread over it until the time box —
# read-only. Run over the checked-in Universal Dependencies fixture.
class RunPricingMeasureTest < Minitest::Test
  M = Nabu::Ops::RunPricing::Measure
  FIXTURES = File.expand_path("../fixtures/ud", __dir__)

  def adapter = Nabu::Adapters::UniversalDependencies.new

  # A clock that moves one second per read: the time box is counted in
  # reads, not in the box's real speed.
  def ticking
    now = 0.0
    -> { now += 1.0 }
  end

  def test_the_sample_gives_the_documents_the_passages_and_the_parse_seconds
    documents = adapter.discover(FIXTURES).to_a.size
    measure = M.take(adapter: adapter, canonical: FIXTURES, seconds: 3600, bytes_per_passage: 1000.0)
    assert measure.taken?, measure.error
    assert_equal documents, measure.documents
    assert_equal documents, measure.sampled, "a box of an hour parses every fixture document"
    assert_operator measure.passages_sampled, :>, documents
    assert_equal measure.passages_sampled, measure.passages, "every document sampled: the count is exact"
    assert_operator measure.parse_seconds, :>, 0
    assert_equal measure.passages * 1000, measure.disk_bytes
    assert_match(/\Aparse sampled .* over #{documents} of #{documents} documents\z/, measure.describe)
  end

  def test_the_time_box_stops_the_sample_and_scales_to_the_whole
    measure = M.take(adapter: adapter, canonical: FIXTURES, seconds: 4, clock: ticking)
    assert measure.taken?
    assert_operator measure.sampled, :<, measure.documents
    assert_operator measure.sampled, :>=, 1
    assert_in_delta measure.documents * measure.per_document, measure.parse_seconds, 1e-9
  end

  # The box holds even when a segment's first document is heavy (the
  # Estonian runosongs: each run's first document reads a 44 MB file and
  # the four runs together took 1m09s of a 60 s box): a segment starts only
  # while its first document, at the heaviest first seen, still fits.
  def test_a_heavy_first_document_per_segment_never_overruns_the_box
    now = 0.0
    heavy = Object.new
    heavy.define_singleton_method(:discover) { |_dir| (1..8).map { |n| "doc#{n}" } }
    heavy.define_singleton_method(:parse) do |_ref|
      now += 17.0
      nil
    end
    measure = M.take(adapter: heavy, canonical: FIXTURES, seconds: 60, clock: -> { now })
    assert measure.taken?, measure.error
    assert_equal 3, measure.sampled, "three runs of 17 s fit; a fourth would pass the box"
    assert_operator measure.parse_seconds_sampled, :<=, 60
  end

  def test_nothing_is_written_under_the_fetched_tree
    Dir.mktmpdir("measure") do |dir|
      tree = File.join(dir, "ud")
      FileUtils.cp_r(FIXTURES, tree)
      before = Dir.glob(File.join(tree, "**", "*")).to_h { |path| [path, File.mtime(path)] }
      M.take(adapter: adapter, canonical: tree, seconds: 3600)
      after = Dir.glob(File.join(tree, "**", "*")).to_h { |path| [path, File.mtime(path)] }
      assert_equal before, after
    end
  end

  # A document the adapter skips by rule (oracc's catalog-only skeletons)
  # or quarantines is a sampled document with no passages — never the end
  # of the measurement.
  def test_a_skipped_or_quarantined_document_counts_with_no_passages
    real = adapter
    skipping = Object.new
    calls = 0
    skipping.define_singleton_method(:discover) { |dir| real.discover(dir) }
    skipping.define_singleton_method(:parse) do |ref|
      calls += 1
      raise Nabu::DocumentSkipped, "catalog-only skeleton" if calls == 1
      raise Nabu::ParseError, "broken" if calls == 2

      real.parse(ref)
    end
    measure = M.take(adapter: skipping, canonical: FIXTURES, seconds: 3600)
    assert measure.taken?, measure.error
    assert_equal measure.documents, measure.sampled
  end

  # The sample walks contiguous runs in discover order, spread over the
  # source — never a random spread (an adapter reading one big file for
  # many documents keeps it between them, as in the loader).
  def test_the_sample_walks_contiguous_runs_spread_over_the_source
    parsed = []
    walker = Object.new
    walker.define_singleton_method(:discover) { |_dir| (0...100).to_a }
    walker.define_singleton_method(:parse) { |ref| parsed << ref }
    Dir.mktmpdir("measure") do |dir|
      M.take(adapter: walker, canonical: dir, seconds: 20, clock: ticking)
    end
    runs = parsed.slice_when { |a, b| b != a + 1 }.to_a
    assert_equal [0, 25, 50, 75], runs.map(&:first)
    assert(runs.all? { |run| run.size > 1 })
  end

  def test_a_tree_that_cannot_be_measured_says_why
    assert_equal "nothing fetched at /nonexistent/x", M.take(adapter: adapter, canonical: "/nonexistent/x").error
    Dir.mktmpdir("measure") do |dir|
      measure = M.take(adapter: adapter, canonical: dir)
      refute measure.taken?
      assert_match(/\Adiscover found no documents/, measure.error)
    end
  end
end
