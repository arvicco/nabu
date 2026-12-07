# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/crawl_positions"

# Crawl positions across boxes (Nabu::Ops::CrawlPositions): a crawl's
# position read offline from its lanes, and this box's newest-seen mark —
# raised, never lowered; a start from an older position refused.
class CrawlPositionsTest < Minitest::Test
  P = Nabu::PacedCrawl
  CP = Nabu::Ops::CrawlPositions

  def setup
    @tmp = Dir.mktmpdir("crawl-positions")
    @held = {}
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def engine(universe:, refused: [])
    P::Engine.new(
      spec: P::Spec.new(name: "books", ledger_file: ".positions-test.json", classes: { denied: "denied" },
                        delay: 0.0, slice: 10,
                        schedule: P::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 2)),
      dir: File.join(@tmp, "canonical", "alpha"), universe: -> { universe },
      held: ->(id) { @held.key?(id) },
      fetch_one: lambda do |id|
        next P::Outcome.new(status: :denied, evidence: { http_status: 403, body_head: "no" }) if refused.include?(id)

        @held[id] = true
        P::Outcome.new(status: :ok, evidence: { http_status: 200, body_head: "" })
      end,
      sleeper: ->(_) {}
    )
  end

  def position(held, settled) = CP::Position.new(slug: "alpha", held: held, settled: settled, at: nil, box: "a")

  def test_a_position_counts_held_and_ledgered_ids_and_the_last_slice
    lane = engine(universe: %w[a b c d], refused: %w[b])
    lane.slice!
    read = CP.read("alpha", { "books" => lane }, box: "box-one")

    assert_equal [3, 4, "box-one"], [read.held, read.settled, read.box]
    refute_nil read.at, "the newest slice time the ledger records"
    assert_nil CP.read("alpha", {})
  end

  def test_the_mark_rises_and_never_falls
    store = CP.new(dir: File.join(@tmp, "local", "trickle"))
    store.record!(position(5, 6))
    store.record!(position(3, 4))
    assert_equal 6, store.seen("alpha").settled
    store.record!(position(7, 9))
    assert_equal 9, store.seen("alpha").settled
    assert_equal File.join(@tmp, "local", "trickle", "alpha.seen.json"), store.path("alpha")
  end

  def test_admit_refuses_an_older_position_and_records_a_newer_one
    store = CP.new(dir: File.join(@tmp, "local", "trickle"))
    store.admit!(position(5, 6))
    error = assert_raises(CP::Refused) { store.admit!(position(4, 5)) }
    assert_match(/OLDER than one this box has already seen/, error.message)

    store.admit!(position(6, 6))
    assert_equal 6, store.seen("alpha").held, "an equal settled count is the same point, admitted"
    store.forget!("alpha")
    store.admit!(position(1, 1))
    assert_equal 1, store.seen("alpha").settled, "after a deliberate forget, an older copy may resume"
  end
end
