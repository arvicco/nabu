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

  # The pass grows with the lemma index, not with the calendar: a run that
  # recorded its input size is scaled to today's.
  def test_a_run_that_recorded_its_input_size_is_scaled_to_todays
    clock = [0.0, 600.0].each
    R.timed(ledger: @ledger, clock: -> { clock.next }, rows: 100_000_000) { :summary }

    assert_equal "estimate: ~20m (last run 10m over 100,000,000 rows; scaled for 200,000,000)",
                 R.estimate_line(@ledger, rows: 200_000_000)
  end

  # A last run with no input size on record (every run before the size was
  # recorded) does not price a grown index: the declared pace over the
  # lemma rows does, and the line names both.
  def test_a_last_run_without_its_input_size_yields_to_the_pace_over_the_lemma_rows
    record(R::STAGE, 1014.0)
    line = R.estimate_line(@ledger, rows: 198_201_492)
    seconds = 198_201_492 * R::SECONDS_PER_ROW

    pace = format("%g", R::SECONDS_PER_ROW * 1e6)
    assert_equal "estimate: ~#{Nabu::Eta.format_seconds(seconds)} (198,201,492 lemma index rows × the declared " \
                 "pace of #{pace} µs a row; the last run, 16m54s, recorded no input size)",
                 line
  end

  def test_with_no_history_the_lemma_rows_price_the_first_run
    line = R.estimate_line(@ledger, rows: 1_000_000)

    assert_match(/\Aestimate: ~\d+s \(1,000,000 lemma index rows × the declared pace of [\d.]+ µs a row; /, line)
    assert line.end_with?("; no run on record)"), line
  end

  def test_a_nil_result_records_nothing
    clock = [0.0, 1.0].each
    assert_nil R.timed(ledger: @ledger, clock: -> { clock.next }) { nil }
    assert_nil Nabu::Store::StageTimings.last(@ledger, kind: "builders", scope: "corpus", stage: R::STAGE)
  end
end
