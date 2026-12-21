# frozen_string_literal: true

require "test_helper"

# Ops::SameSentenceRefresh: `rake builders:same_sentence` prints its price
# before it starts and records its own run, so the next one is priced.
class SameSentenceRefreshTest < Minitest::Test
  R = Nabu::Ops::SameSentenceRefresh

  def setup
    @ledger = Nabu::Store::Ledger.migrate!(Sequel.sqlite)
  end

  def teardown = @ledger.disconnect

  def record(stage, seconds)
    Nabu::Store::StageTimings.record!(@ledger, kind: "builders", scope: "corpus", stage: stage, seconds: seconds)
  end

  def test_with_no_history_the_line_says_so
    assert_equal "estimate: first run — no estimate", R.estimate_line(@ledger)
    assert_equal "estimate: first run — no estimate", R.estimate_line(nil)
  end

  # Before its own first row, the builder refresh's lemma-rollups stage —
  # the same pass — prices it, and the line names that basis.
  def test_the_builder_refreshs_lemma_rollups_stage_prices_the_first_run
    record("lemma rollups", 1596.0)
    line = R.estimate_line(@ledger)

    assert_match(/\Aestimate: ~26m36s \(no run of its own on record; the builder refresh's lemma rollups stage/,
                 line)
  end

  def test_its_own_last_run_governs_once_recorded
    record("lemma rollups", 1596.0)
    clock = [100.0, 1720.0].each
    value = R.timed(ledger: @ledger, clock: -> { clock.next }) { :summary }

    assert_equal :summary, value
    assert_equal "estimate: ~27m (last run 27m)", R.estimate_line(@ledger)
  end

  def test_a_nil_result_records_nothing
    clock = [0.0, 1.0].each
    assert_nil R.timed(ledger: @ledger, clock: -> { clock.next }) { nil }
    assert_nil Nabu::Store::StageTimings.last(@ledger, kind: "builders", scope: "corpus", stage: R::STAGE)
  end
end
