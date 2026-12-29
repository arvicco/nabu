# frozen_string_literal: true

require "test_helper"

# Store::StageTimings (P78-r1): the durable per-stage wall-time
# record under the history ledger — what the ETA line reads. Append-only
# history keyed (kind, scope, stage); the LATEST row governs; +rows+
# carries the run's work size so the estimate can scale by drift.
class StageTimingsTest < Minitest::Test
  def setup
    @ledger = Nabu::Store::Ledger.migrate!(Sequel.sqlite)
  end

  def teardown = @ledger.disconnect

  def test_record_and_last_roundtrip
    at = Time.utc(2026, 8, 18, 12, 0, 0)
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "kanripo",
                                               stage: "load", seconds: 348.2, rows: 5_122, at: at)
    row = Nabu::Store::StageTimings.last(@ledger, kind: "rebuild", scope: "kanripo", stage: "load")
    assert_in_delta 348.2, row[:seconds]
    assert_equal 5_122, row[:rows]
    # SQLite stores the naive timestamp; Sequel reads it back in local time —
    # compare the wall-clock value, the ledger convention.
    assert_equal at.strftime("%F %T"), row[:finished_at].strftime("%F %T")
  end

  # The write-path forecast's rate: the latest ROWED row of any scope.
  def test_rate_is_the_latest_rowed_rows_seconds_per_row_of_any_scope
    timings = Nabu::Store::StageTimings
    assert_nil timings.rate(nil, kind: "sync", stage: "fts_shadow"), "no ledger, no rate"
    assert_nil timings.rate(@ledger, kind: "sync", stage: "fts_shadow"), "no row, no rate"
    timings.record!(@ledger, kind: "sync", scope: "ndl", stage: "fts_shadow", seconds: 3_000, rows: 100_000_000)
    timings.record!(@ledger, kind: "sync", scope: "corpus", stage: "fts_shadow", seconds: 1_000, rows: 50_000_000)
    timings.record!(@ledger, kind: "sync", scope: "x", stage: "fts_shadow", seconds: 9, rows: nil)

    assert_in_delta 1_000 / 50_000_000.0, timings.rate(@ledger, kind: "sync", stage: "fts_shadow"), 1e-15,
                    "the latest row that recorded its size governs, whatever its scope"
  end

  def test_history_appends_and_the_latest_row_governs
    2.times do |i|
      Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "corpus",
                                                 stage: "timeline", seconds: 10.0 + i,
                                                 at: Time.utc(2026, 8, 17 + i))
    end
    assert_equal 2, @ledger[:stage_timings].count, "append-only history, never an upsert"
    row = Nabu::Store::StageTimings.last(@ledger, kind: "rebuild", scope: "corpus", stage: "timeline")
    assert_in_delta 11.0, row[:seconds], 0.001, "the LATEST row governs the estimate"
  end

  def test_the_key_is_the_full_triple
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "kanripo",
                                               stage: "load", seconds: 5.0)
    assert_nil Nabu::Store::StageTimings.last(@ledger, kind: "sync", scope: "kanripo", stage: "load")
    assert_nil Nabu::Store::StageTimings.last(@ledger, kind: "rebuild", scope: "cbeta", stage: "load")
    assert_nil Nabu::Store::StageTimings.last(@ledger, kind: "rebuild", scope: "kanripo", stage: "parse")
  end

  def test_rows_is_optional_history_without_a_denominator_is_still_history
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "corpus",
                                               stage: "analyze", seconds: 2.5)
    row = Nabu::Store::StageTimings.last(@ledger, kind: "rebuild", scope: "corpus", stage: "analyze")
    assert_nil row[:rows]
  end

  # The module convention (QuarantineBaseline): a pre-009 ledger reads as
  # "no history" and record! declines rather than crashing — read paths
  # never migrate.
  def test_a_pre_009_ledger_degrades_honestly
    bare = Sequel.sqlite
    assert_nil Nabu::Store::StageTimings.last(bare, kind: "rebuild", scope: "corpus", stage: "timeline")
    Nabu::Store::StageTimings.record!(bare, kind: "rebuild", scope: "corpus",
                                            stage: "timeline", seconds: 1.0) # must not raise
    refute bare.table_exists?(:stage_timings)
  ensure
    bare&.disconnect
  end

  def test_a_nil_ledger_reads_as_no_history
    assert_nil Nabu::Store::StageTimings.last(nil, kind: "rebuild", scope: "corpus", stage: "timeline")
    assert_empty Nabu::Store::StageTimings.latest_per_stage(nil, kind: "rebuild")
  end

  # The whole-run view (the reconstruction plan's rebuild estimate): the
  # governing row of every (scope, stage) under one kind, nothing else.
  def test_latest_per_stage_keeps_the_governing_row_of_each_scope_and_stage
    record = lambda do |scope, stage, seconds, kind: "rebuild"|
      Nabu::Store::StageTimings.record!(@ledger, kind: kind, scope: scope, stage: stage, seconds: seconds)
    end
    record.call("corpus", "timeline", 10.0)
    record.call("corpus", "timeline", 12.0)
    record.call("kanripo", "load", 30.0)
    record.call("corpus", "fts_lemma", 100.0)
    record.call("kanripo", "load", 40.0, kind: "sync")

    rows = Nabu::Store::StageTimings.latest_per_stage(@ledger, kind: "rebuild")
    assert_equal [["corpus", "fts_lemma", 100.0], ["corpus", "timeline", 12.0], ["kanripo", "load", 30.0]],
                 rows.map { |row| [row[:scope], row[:stage], row[:seconds]] }.sort
  end

  # -- the fitted unit price (a fixed part plus a per-row part) -------------

  # The rewrite rows of 2026-12-26 as the ledger holds them: a tiny run
  # carries the ~27 s fixed tail, so its seconds-per-row (7.16 s for 4
  # rows) scaled to 7,697 rows priced the rewrite at ~919 minutes; the
  # same slice was rewritten in 99 s.
  DECEMBER_REWRITES = [["usep", 4, 28.66], ["first1k-greek", 48, 27.09], ["dharma-khmer", 458, 27.52],
                       ["sii-clean", 7_131, 33.90], ["papyri-ddbdp", 13_382, 41.65],
                       ["tipitaka-lk", 28_026, 52.27], ["perseus-greek", 50, 26.03]].freeze

  def plant_rewrites(rows = DECEMBER_REWRITES)
    rows.each do |scope, count, seconds|
      Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: scope, stage: "fts_rewrite",
                                                 seconds: seconds, rows: count)
    end
  end

  def test_the_fit_is_a_fixed_part_plus_a_per_row_part_over_every_rated_run
    timings = Nabu::Store::StageTimings
    assert_nil timings.fit(nil, kind: "sync", stage: "fts_rewrite")
    assert_nil timings.fit(@ledger, kind: "sync", stage: "fts_rewrite"), "no rows, no fit"
    plant_rewrites
    timings.record!(@ledger, kind: "sync", scope: "x", stage: "fts_rewrite", seconds: 9, rows: nil) # unrated

    fit = timings.fit(@ledger, kind: "sync", stage: "fts_rewrite")
    assert_equal 7, fit.runs
    assert_in_delta 27.4, fit.fixed, 0.5, "the fixed tail"
    assert_in_delta 0.00093, fit.per_row, 0.0001, "about a millisecond a row"
    assert_in_delta fit.fixed + (fit.per_row * 7_697), fit.seconds(7_697), 1e-9
    assert_operator fit.seconds(7_697), :<, 60, "7,697 rows price in seconds, never 919 minutes"
    assert_equal 28_026, fit.max_rows
    assert_operator fit.worst_miss, :>=, 1.0
    assert_operator fit.worst_miss, :<, 1.2
  end

  def test_a_fit_never_goes_negative
    timings = Nabu::Store::StageTimings
    plant_rewrites([["a", 10, 50.0], ["b", 1_000, 40.0], ["c", 2_000, 30.0]]) # falling with size
    fit = timings.fit(@ledger, kind: "sync", stage: "fts_rewrite")
    assert_in_delta 0.0, fit.per_row
    assert_in_delta 40.0, fit.fixed

    @ledger[:stage_timings].delete
    plant_rewrites([["a", 1_000, 1.0], ["b", 2_000, 10.0]]) # a negative intercept
    fit = timings.fit(@ledger, kind: "sync", stage: "fts_rewrite")
    assert_operator fit.fixed, :>=, 0.0
    assert_operator fit.per_row, :>, 0.0
  end

  def test_one_rated_run_or_one_row_count_is_no_fit
    plant_rewrites([["a", 10, 50.0], ["b", 10, 40.0]])
    assert_nil Nabu::Store::StageTimings.fit(@ledger, kind: "sync", stage: "fts_rewrite")
  end

  # The price the classifier and the preflight read: the fit inside the
  # measured range; past the biggest measured run, never below that run's
  # own pace scaled (no extrapolation passed off as measurement).
  def test_the_unit_price_reads_the_fit_and_never_extrapolates_below_the_biggest_run
    timings = Nabu::Store::StageTimings
    assert_nil timings.unit_price(@ledger, kind: "sync", stage: "fts_rewrite", rows: 10)
    plant_rewrites([["usep", 4, 28.66]])
    one = timings.unit_price(@ledger, kind: "sync", stage: "fts_rewrite", rows: 8)
    assert_in_delta 57.32, one.seconds, 0.01, "one rated run: its pace scaled"
    assert_match(/one rated fts_rewrite run/, one.basis)

    plant_rewrites
    inside = timings.unit_price(@ledger, kind: "sync", stage: "fts_rewrite", rows: 7_697)
    assert_operator inside.seconds, :<, 60
    assert_match(%r{fit over 8 fts_rewrite runs: [\d.]+s \+ [\d.]+ ms/row}, inside.basis)

    past = timings.unit_price(@ledger, kind: "sync", stage: "fts_rewrite", rows: 1_000_000)
    assert_in_delta 52.27 * 1_000_000 / 28_026, past.seconds, 0.5, "the biggest run's pace, scaled"
    assert_match(/past the biggest measured run/, past.basis)
  end

  # -- forecast against measurement ------------------------------------------

  def test_a_forecast_is_recorded_beside_its_measurement_and_a_miss_past_5x_is_flagged
    timings = Nabu::Store::StageTimings
    at = Time.utc(2026, 12, 26, 7, 41, 58)
    timings.record!(@ledger, kind: "sync", scope: "perseus-latin", stage: "fts_rewrite", seconds: 99.2, rows: 7_697,
                             at: at, forecast: 55_140.0)
    timings.record!(@ledger, kind: "sync", scope: "papyri", stage: "fts_rewrite", seconds: 41.7, rows: 13_382,
                             at: at + 60, forecast: 40.0)
    timings.record!(@ledger, kind: "sync", scope: "slow", stage: "fts_shadow", seconds: 6_000.0, rows: 9,
                             at: at + 120, forecast: 600.0)
    timings.record!(@ledger, kind: "sync", scope: "plain", stage: "fts_append", seconds: 30.0, rows: 9, at: at + 180)

    checks = timings.forecast_checks(@ledger)
    assert_equal %w[perseus-latin papyri slow], checks.map(&:scope), "only stages that printed a forecast"
    misses = timings.forecast_misses(@ledger)
    assert_equal([%w[perseus-latin over], %w[slow under]], misses.map { |m| [m.scope, m.direction] })
    assert_in_delta 55_140.0 / 99.2, misses.first.ratio, 0.01
    assert_equal 4, timings.latest_per_stage(@ledger, kind: "sync").size, "forecast rows never join the sync view"
    assert_in_delta 30.0, timings.last(@ledger, kind: "sync", scope: "plain", stage: "fts_append")[:seconds]
  end

  def test_the_forecast_check_lines_name_every_miss_or_say_all_held
    timings = Nabu::Store::StageTimings
    assert_empty timings.forecast_lines(nil)
    assert_equal ["index forecasts: none recorded yet (each index write records its printed forecast beside " \
                  "its measured time)"], timings.forecast_lines(@ledger)
    at = Time.utc(2026, 12, 26, 7, 41, 58)
    timings.record!(@ledger, kind: "sync", scope: "papyri", stage: "fts_rewrite", seconds: 41.7, rows: 13_382,
                             at: at, forecast: 40.0)
    assert_equal ["index forecasts: 1 recorded, every one within 5x of its measured time"],
                 timings.forecast_lines(@ledger)
    timings.record!(@ledger, kind: "sync", scope: "perseus-latin", stage: "fts_rewrite", seconds: 99.2, rows: 7_697,
                             at: at + 60, forecast: 55_140.0)
    lines = timings.forecast_lines(@ledger)
    assert_equal "index forecasts: 2 recorded, 1 missed by more than 5x:", lines.first
    assert_match(/⚠ perseus-latin fts_rewrite \(7,697 rows\) .*: forecast 919m00s, measured 1m39s — 556x over/,
                 lines[1])
  end

  # The doctor names the newest misses only, newest first, and counts the
  # older ones: the list never grows with the ledger.
  def test_the_forecast_lines_name_the_newest_misses_and_count_the_rest
    timings = Nabu::Store::StageTimings
    at = Time.utc(2026, 12, 1)
    count = timings::MISS_LINES + 3
    count.times do |index|
      timings.record!(@ledger, kind: "sync", scope: "s#{index}", stage: "fts_rewrite", seconds: 10.0, rows: 100,
                               at: at + (index * 60), forecast: 100.0)
    end
    lines = timings.forecast_lines(@ledger)
    assert_equal "index forecasts: #{count} recorded, #{count} missed by more than 5x (the newest " \
                 "#{timings::MISS_LINES}):", lines.first
    assert_equal timings::MISS_LINES + 2, lines.size
    assert_match(/⚠ s#{count - 1} /, lines[1], "newest first")
    assert_equal "  … and 3 older misses", lines.last
  end
end
