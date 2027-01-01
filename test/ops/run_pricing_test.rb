# frozen_string_literal: true

require "test_helper"
require "nabu/ops/run_pricing"
require "nabu/store/ledger"

# The ask rule's prices (Nabu::Ops::RunPricing): the rate table computed
# live from the stage-timings ledger, the price of a re-load, a first load,
# a crawl and a command kind, the limit, and the rule that decides from the
# price whether a loop start runs without asking or files a request.
#
# The ledger rows below are the box's own, as read on 2026-12-23: the 22
# syncs of the 30 days before that indexed 100,000 passages or more (their
# fts_append row and the load row of the same run), and the planner-pass
# (analyze) times of the window. The replay cases are the eight requests
# the loop filed on 2026-12-23, each priced from the ledger as it stood at
# filing and from the parse measurements the lanes took that day.
class RunPricingTest < Minitest::Test
  P = Nabu::Ops::RunPricing
  T = Nabu::Store::StageTimings

  # [scope, fts_append seconds, fts_append rows, load seconds, finished at]
  SYNCS = [
    ["edcs", 29.266, 513_781, 453.603, "2026-11-28 10:30:00"],
    ["e-rara", 99.383, 106_677, 120.452, "2026-11-29 01:52:02"],
    ["ycoe", 23.429, 109_657, 34.795, "2026-11-29 10:07:56"],
    ["saga-corpus", 34.698, 101_308, 14.628, "2026-11-29 18:05:27"],
    ["pceec2", 38.936, 105_382, 24.664, "2026-11-29 18:08:41"],
    ["mqdq", 24.228, 346_887, 17.935, "2026-11-30 19:43:26"],
    ["adl", 32.955, 520_701, 32.712, "2026-12-07 21:00:13"],
    ["nysvenska", 26.727, 222_049, 32.704, "2026-12-08 03:25:08"],
    ["sdhk", 24.601, 150_522, 21.168, "2026-12-08 03:26:05"],
    ["memo", 38.592, 269_728, 91.668, "2026-12-08 03:44:08"],
    ["ambuda", 148.630, 111_972, 138.450, "2026-12-11 05:06:38"],
    ["rkts-kanjur", 233.624, 1_182_652, 532.719, "2026-12-11 05:22:38"],
    ["dsbc", 24.899, 162_308, 21.761, "2026-12-11 05:33:27"],
    ["nrich-geumseokmun", 31.317, 106_858, 60.510, "2026-12-12 18:02:43"],
    ["biblia-medieval", 26.687, 215_662, 15.029, "2026-12-13 01:19:59"],
    ["mhdbdb", 168.987, 1_500_502, 196.691, "2026-12-13 04:34:53"],
    ["doec", 37.972, 202_251, 24.645, "2026-12-20 20:18:23"],
    ["cab-manuscripts", 25.565, 231_012, 13.763, "2026-12-21 07:55:58"],
    ["lnb-newspapers", 659.796, 1_196_901, 2424.321, "2026-12-23 07:05:32"],
    ["oracc", 42.983, 114_034, 166.073, "2026-12-23 07:12:36"],
    ["hgds", 26.028, 301_647, 9.290, "2026-12-23 07:32:26"],
    ["mitra-parallel", 158.242, 3_381_310, 273.796, "2026-12-23 19:36:32"]
  ].freeze

  # The analyze (planner statistics) times of the window, seconds.
  ANALYZES = [246.3, 246.4, 245.2, 246.0, 249.1, 256.1, 267.4, 274.1, 273.9, 268.6, 301.0, 335.1, 336.2, 336.5,
              337.5, 335.6, 334.3, 333.2, 346.2, 331.7, 332.8, 331.9, 332.6, 323.7, 351.2, 385.9, 364.3, 498.7,
              368.9, 309.3, 327.0, 325.7, 329.9].freeze

  TODAY = Date.new(2026, 12, 23)

  def memory_ledger = Nabu::Store::Ledger.migrate!(Nabu::Store.connect("sqlite::memory:"))

  def at(text) = Time.parse(text)

  def rate_ledger
    ledger = memory_ledger
    SYNCS.each do |scope, index, rows, load, finished|
      T.record!(ledger, kind: "sync", scope: scope, stage: "load", seconds: load, rows: 1000, at: at(finished) - 120)
      T.record!(ledger, kind: "sync", scope: scope, stage: "fts_append", seconds: index, rows: rows, at: at(finished))
    end
    ANALYZES.each_with_index do |seconds, day|
      T.record!(ledger, kind: "sync", scope: "s#{day}", stage: "analyze", seconds: seconds,
                        at: at("2026-11-26 03:00:00") + (day * 86_400 * 27 / ANALYZES.size))
    end
    ledger
  end

  def rates = @rates ||= P::RateTable.from(rate_ledger, today: TODAY)

  # -- the rate table ------------------------------------------------------------

  def test_the_rate_table_is_computed_from_the_ledger_s_own_syncs
    assert_equal 22, rates.syncs
    refute rates.whole_ledger
    assert_in_delta 1.46e-4, rates.load_p50, 2.0e-6, "the write allowance: the median load rate"
    # The design note read ≈1.35 ms; the linear-interpolated 90th
    # percentile of the 22 rates is 1.226 ms (between e-rara and ambuda).
    assert_in_delta 1.226e-3, rates.load_p90, 5.0e-6, "the unmeasured parse: the 90th percentile"
    assert_in_delta 3.5e-4, rates.index_p75, 2.5e-5
    assert_in_delta 6 * 60, rates.analyze_p75, 30
    assert_in_delta 2.025e-3, rates.load_max, 1.0e-6, "the worst rate: lnb-newspapers"
    assert_match(/\Arate table of 2026-12-23: 22 sync\(s\)\z/, rates.stamp)
  end

  def test_a_sync_under_the_row_floor_or_without_its_load_row_is_not_a_rate
    ledger = rate_ledger
    T.record!(ledger, kind: "sync", scope: "tiny", stage: "load", seconds: 900, rows: 5, at: at("2026-12-22 10:00:00"))
    T.record!(ledger, kind: "sync", scope: "tiny", stage: "fts_append", seconds: 90, rows: 99_999,
                      at: at("2026-12-22 10:01:00"))
    T.record!(ledger, kind: "sync", scope: "orphan", stage: "fts_append", seconds: 900, rows: 200_000,
                      at: at("2026-12-22 11:00:00"))
    assert_equal 22, P::RateTable.from(ledger, today: TODAY).syncs
  end

  def test_too_few_syncs_in_the_window_read_the_whole_ledger_and_say_so
    table = P::RateTable.from(rate_ledger, today: Date.new(2027, 3, 1))
    assert table.whole_ledger
    assert_equal 22, table.syncs
    assert_match(/the whole ledger \(under 5 syncs in the last 30 days\)/, table.stamp)
    assert P::RateTable.from(memory_ledger, today: TODAY).empty?
    assert P::RateTable.from(nil, today: TODAY).empty?
  end

  # -- the limit -----------------------------------------------------------------

  def test_the_limit_is_three_times_the_estimate_floored_and_rounded_up
    assert_equal 15 * 60, P.limit_for(60), "the 15-minute floor"
    assert_equal 15 * 60, P.limit_for(5 * 60)
    assert_equal 30 * 60, P.limit_for(6 * 60), "18m rounds up to 30m"
    assert_equal 105 * 60, P.limit_for(33 * 60), "99m rounds up to 1h45m"
    assert_equal 90 * 60, P.limit_for(30 * 60)
  end

  def test_a_caller_s_hours_may_lower_the_limit_never_raise_it
    price = P::Price.new(seconds: 33 * 60, note: "ledger")
    assert_equal [105 * 60.0, "3× the estimate of 33m, rounded up to 1h45m; the run is stopped cleanly there"],
                 P.limit(price: price)
    seconds, reason = P.limit(price: price, given: 3600)
    assert_equal 3600.0, seconds
    assert_equal "asked by the loop: under the 3× limit of 1h45m", reason
    error = assert_raises(P::Unpriced) { P.limit(price: price, given: 2 * 3600) }
    assert_equal "the limit may be at most 3× the price (~33m → 1h45m); --hours 2 is over it", error.message
    no_price = P::Price.new(seconds: nil, note: "no rate of this kind on record — asked whatever its size")
    assert_match(/give the limit it asks with --hours N\z/,
                 assert_raises(P::Unpriced) { P.limit(price: no_price) }.message)
    assert_equal 7200.0, P.limit(price: no_price, given: 7200).first
  end

  # The reason states the factor and nothing it does not follow: a card
  # read "3× the estimate (the worst load rate … was 3.8× the usual one)",
  # a measured figure beside a fixed factor that ignores it.
  def test_a_load_s_limit_reason_states_the_factor_without_citing_a_rate_it_does_not_follow
    _, reason = P.limit(price: P::Price.new(seconds: 33 * 60, note: "x"))
    assert_equal "3× the estimate of 33m, rounded up to 1h45m; the run is stopped cleanly there", reason
    refute_match(/worst load rate/, reason)
    _, floored = P.limit(price: P::Price.new(seconds: 120, note: "x"))
    assert_equal "the 15m floor (3× the estimate of 2m is under it); the run is stopped cleanly there", floored
  end

  # -- the rule --------------------------------------------------------------------

  def test_with_no_budget_every_job_over_the_line_asks_and_none_under_it
    over = P::Price.new(seconds: (30 * 60) + 1, note: "x")
    under = P::Price.new(seconds: 30 * 60, note: "x")
    assert P.ask?(price: over, tally: 0, budget: 0)
    refute P.ask?(price: under, tally: 0, budget: 0)
    assert P.ask?(price: P::Price.new(seconds: nil, note: "no rate"), tally: 0), "no price always asks"
    assert_equal "priced 30m00s, over the 30m line; the phase budget for longer jobs is 0",
                 P.decide(price: over, tally: 0, budget: 0).why.sub("30m01s", "30m00s")
  end

  # The owner's ruling: the half-hour line for one job stays, and the loop
  # may start jobs over it unasked while such jobs total at most one hour
  # of price per phase (counted from the gate mark). A job priced over the
  # hour is always asked.
  def test_the_phase_allowance_is_one_hour_of_price
    assert_equal 3600, P::PHASE_BUDGET
    under = P::Price.new(seconds: 30 * 60, note: "x")
    refute P.ask?(price: under, tally: 3600), "under the line runs unasked whatever the tally"
    forty = P::Price.new(seconds: 40 * 60, note: "x")
    refute P.ask?(price: forty, tally: 0), "40m inside the hour"
    refute P.ask?(price: forty, tally: 20 * 60), "40m + 20m = the hour exactly: at most one hour"
    assert P.ask?(price: forty, tally: (20 * 60) + 1), "the hour would be passed"
    assert_equal "priced 40m, over the 30m line, inside the phase allowance (1h of 1h)",
                 P.decide(price: forty, tally: 20 * 60).why
    hour = P::Price.new(seconds: 3600, note: "x")
    refute P.ask?(price: hour, tally: 0), "a job priced at the hour fits an unused allowance"
    long = P::Price.new(seconds: 3601, note: "x")
    assert P.ask?(price: long, tally: 0), "a job priced over the hour is always asked"
    assert_match(/\Apriced [^,]+, over the 30m line and over the phase allowance for longer jobs \(1h\) by itself\z/,
                 P.decide(price: long, tally: 0).why)
  end

  def test_a_phase_budget_lets_longer_jobs_through_until_the_tally_spends_it
    oracc = P::Price.new(seconds: 42 * 60, note: "x")
    refute P.ask?(price: oracc, tally: 0, budget: 3600), "42m inside a one-hour allowance"
    assert P.ask?(price: oracc, tally: 42 * 60, budget: 3600), "the next long job of the phase asks"
    decision = P.decide(price: oracc, tally: 42 * 60, budget: 3600)
    assert_match(/the phase allowance for longer jobs \(1h\) would be passed — 42m already started unasked/,
                 decision.why)
  end

  Card = Struct.new(:started_by, :approval, :price_seconds, :started_at, :kind, keyword_init: true) do
    def initialize(kind: "load", **rest) = super
  end

  def test_the_tally_counts_the_loop_s_unasked_over_the_line_starts_since_the_gate
    gate = at("2026-12-23 00:00:00")
    cards = [
      # A paced crawl draws on no allowance (the owner's ruling of 2027-01-01).
      Card.new(kind: "crawl", started_by: "loop", approval: nil, price_seconds: 9000, started_at: gate + 60),
      Card.new(started_by: "loop", approval: nil, price_seconds: 2520, started_at: gate + 60),
      Card.new(started_by: "loop", approval: nil, price_seconds: 600, started_at: gate + 60), # under the line
      Card.new(started_by: "loop", approval: "20261223-load-x", price_seconds: 4000, started_at: gate + 60), # asked
      Card.new(started_by: "owner", approval: nil, price_seconds: 4000, started_at: gate + 60),
      Card.new(started_by: "loop", approval: nil, price_seconds: 4000, started_at: gate - 60) # before the gate
    ]
    assert_equal 2520, P.tally(cards: cards, since: gate)
    assert_equal 6520, P.tally(cards: cards, since: nil)
    primed = Struct.new(:started_by, :approval, :price_seconds, :started_at, :queued?, :kind, keyword_init: true)
    cards << primed.new(started_by: "loop", approval: nil, price_seconds: 2400, started_at: nil, queued?: true,
                        kind: "load")
    assert_equal 4920, P.tally(cards: cards, since: gate), "primed by the loop, its process not begun yet: counted"
  end

  # -- the replay of the eight requests of 2026-12-23 ----------------------------
  # (decided as on that day: no phase allowance — budget: 0)

  # A measurement as the lanes took it: +documents+, the parse of them in
  # +parse+ seconds, +passages+ in all.
  def measured(documents:, parse:, passages:)
    P::Measure.new(documents: documents, sampled: 1000, parse_seconds_sampled: parse * 1000.0 / documents,
                   passages_sampled: (passages * 1000.0 / documents).round, bytes_per_passage: 900.0)
  end

  NOT_MEASURED = P::Measure.unmeasured("the sample was not taken")

  def first_load(slug, **args) = P.first_load(slug: slug, rates: rates, **args)

  def assert_price(expected, price, slug)
    assert_in_delta expected, price.seconds, expected * 0.05, "#{slug}: #{price.render}"
  end

  # Request 10 (lnb-newspapers): parse measured on the archives at 46m.
  def test_replay_lnb_newspapers_is_filed
    price = first_load("lnb-newspapers", measure: measured(documents: 56_999, parse: 46 * 60, passages: 1_196_901))
    assert_price 62 * 60, price, "lnb-newspapers"
    assert P.ask?(price: price, tally: 0, budget: 0)
    assert_match(/\Afirst load: parse sampled .* → 46m; write 0\.14\d ms × 1,196,9\d\d; index 0\.3\d\d ms × /,
                 price.note)
    assert_equal 56_999, price.changes["documents"]
    assert_in_delta 1_196_901 * 900, price.changes["disk_bytes"], 1_000_000
  end

  # Request 11 (mitra-parallel): parse measured at 6m36s.
  def test_replay_mitra_parallel_is_filed
    price = first_load("mitra-parallel", measure: measured(documents: 16_172, parse: 396, passages: 3_381_310))
    assert_price 40 * 60, price, "mitra-parallel"
    assert P.ask?(price: price, tally: 0, budget: 0)
  end

  # Request 12 (skvr): 12,000 lines a second measured, ~2,000,000 lines —
  # under the line at the midpoint; the sampled count decides.
  def test_replay_skvr_is_decided_by_the_sampled_count
    mid = first_load("skvr", measure: measured(documents: 89_247, parse: 167, passages: 2_000_000))
    assert_price((25 * 60) + 19, mid, "skvr")
    refute P.ask?(price: mid, tally: 0, budget: 0), "not filed at the midpoint"
    high = first_load("skvr", measure: measured(documents: 89_247, parse: 209, passages: 2_500_000))
    assert_price((30 * 60) + 9, high, "skvr at 2.5M")
  end

  # The rows priced at the 90th-percentile rate: the design note's figures
  # read p90 ≈1.35 ms; at the ledger's 1.226 ms they come out lower (erab
  # 67m → 62m, giellalt unsampled 52m → 48m, vnsk 21m23s → 19m47s), every
  # verdict unchanged.
  P90_NOTE = 1.35e-3

  # Request 13 (erab): the parse not measured — the 90th-percentile rate.
  def test_replay_erab_is_filed_unless_a_sample_measures_a_faster_parse
    price = first_load("erab", measure: NOT_MEASURED, passages: 2_000_000)
    assert_price (67 * 60) - (2_000_000 * (P90_NOTE - rates.load_p90)), price, "erab"
    assert P.ask?(price: price, tally: 0, budget: 0)
    assert_match(/\Afirst load: parse not measured \(the sample was not taken\): the 90th-percentile rate /,
                 price.note)
    error = assert_raises(P::Unpriced) { first_load("erab", measure: NOT_MEASURED) }
    assert_match(/give the passages it loads with --passages N/, error.message)
  end

  # Request 14 (giellalt-corpus): unsampled it asks; sampled at the median
  # rate it does not.
  def test_replay_giellalt_corpus_is_not_filed_once_sampled
    unsampled = first_load("giellalt-corpus", measure: NOT_MEASURED, passages: 1_500_000)
    assert_price (52 * 60) - (1_500_000 * (P90_NOTE - rates.load_p90)), unsampled, "giellalt-corpus unsampled"
    assert P.ask?(price: unsampled, tally: 0, budget: 0)
    sampled = first_load("giellalt-corpus", measure: measured(documents: 23_213, parse: 219, passages: 1_500_000))
    assert_price 22 * 60, sampled, "giellalt-corpus sampled"
    refute P.ask?(price: sampled, tally: 0, budget: 0)
  end

  # Request 16 (vnsk): ~500,000 passages, parse not measured.
  def test_replay_vnsk_is_not_filed
    price = first_load("vnsk", measure: NOT_MEASURED, passages: 500_000)
    assert_price (21 * 60) + 23 - (500_000 * (P90_NOTE - rates.load_p90)), price, "vnsk"
    refute P.ask?(price: price, tally: 0, budget: 0)
  end

  # ud's ledger as it stood at filing: the sync of 2026-12-13.
  def ud_ledger
    ledger = memory_ledger
    [["fetch", 21.1, nil], ["load", 101.21, 107], ["index_slice", 21.20, nil], ["fts_append", 21.20, 1972],
     ["fts_merge", 0.24, nil], ["postings_swaps", 0.0015, nil], ["clarify_slice", 0.09, 108],
     ["translations_slice", 0.05, 14_144], ["lemma_rollups", 8.44, nil]].each_with_index do |(stage, seconds, rows), i|
      T.record!(ledger, kind: "sync", scope: "ud", stage: stage, seconds: seconds, rows: rows,
                        at: at("2026-12-13 08:26:17") + (i * 10))
    end
    ledger
  end

  # Request 15 (ud) — THE TREEBANK LOAD: the request filed for it asked two
  # hours on a builder's guess while the ledger said 1m41s for its load
  # stage. Priced from the ledger it is a few minutes and is never filed.
  def test_the_treebank_load_is_never_asked_on_a_builders_guess
    price = P.load(ledger: ud_ledger, slug: "ud", rates: rates,
                   measure: measured(documents: 142, parse: 30, passages: 84_588))
    assert_price (8 * 60) + 45, price, "ud"
    refute P.ask?(price: price, tally: 0, budget: 0), "priced under the line: no request"
    assert_match(/\Are-load: load 1m41s over 107 documents scaled to 142 = 2m14s; /, price.note)
    assert_match(/index 21s \(its last index write: 1,972 rows fts_append, 2026-12-13\)/, price.note)
    limit, = P.limit(price: price)
    assert_equal 30 * 60, limit, "stopped cleanly at 30m, not the guessed 2h"
    assert_raises(P::Unpriced) { P.limit(price: price, given: 2 * 3600) }
  end

  # A queued load started by its id, its parse not measured: the load
  # stage is scaled by the last count plus the backlog fetched since, not
  # offered as the last run's figure; with loads on record that count the
  # documents written, the fit prices the documents read and written apart.
  def test_an_unmeasured_re_load_scales_by_its_backlog_and_follows_the_fit_when_one_exists
    ledger = ud_ledger
    price = P.load(ledger: ledger, slug: "ud", rates: rates, measure: NOT_MEASURED, added: 35)
    assert_match(/\Are-load: load 1m41s over 107 documents scaled to 142 \(those \+ the 35 fetched since\) = 2m14s; /,
                 price.note)

    [[100_000, 0, 100.0], [100_000, 20_000, 160.0]].each do |read, written, seconds|
      T.record!(ledger, kind: "sync", scope: "ud", stage: "load", seconds: seconds, rows: read, written: written)
    end
    fitted = P.load(ledger: ledger, slug: "ud", rates: rates, measure: NOT_MEASURED, added: 10_000)
    assert_match(/\Are-load: load 2m20s for 110,000 documents read and the 10,000 fetched since written \(fitted /,
                 fitted.note)
  ensure
    ledger&.disconnect
  end

  # oracc's ledger as it stood at filing: the whole-slice index timing of
  # 2026-09-26 (32m16s, no row count — the older write grain) and the
  # sync of 2026-12-20, which wrote no index.
  def oracc_ledger
    ledger = memory_ledger
    [["load", 128.01, 118_367, "2026-09-26 12:27:47"], ["dictionary_lane", 92.98, nil, "2026-09-26 12:29:20"],
     ["index_slice", 1936.41, nil, "2026-09-26 13:01:58"], ["postings_swaps", 0.74, nil, "2026-09-26 13:01:59"],
     ["fetch", 4277.06, nil, "2026-12-20 22:21:56"], ["load", 138.97, 122_113, "2026-12-20 22:24:17"],
     ["dictionary_lane", 67.31, nil, "2026-12-20 22:25:25"], ["lemma_rollups", 11.64, nil, "2026-12-20 22:27:14"],
     ["analyze", 368.92, nil, "2026-12-20 22:33:35"]].each do |stage, seconds, rows, finished|
      T.record!(ledger, kind: "sync", scope: "oracc", stage: stage, seconds: seconds, rows: rows, at: at(finished))
    end
    ledger
  end

  # Request 9 (oracc). The design note priced it 42m from the September
  # slice timing (a whole-slice rewrite, no row count); the index now
  # writes document by document and that figure is no price. Priced from
  # rows it is about ten minutes — it ran 8m09s — and is not filed.
  def test_replay_oracc_is_priced_from_rows_not_the_september_slice_timing
    price = P.load(ledger: oracc_ledger, slug: "oracc", rates: rates,
                   measure: measured(documents: 130_607, parse: 120, passages: 114_034))
    assert_price 10 * 60, price, "oracc"
    refute_match(/32m/, price.note)
    assert_match(/dictionary_lane 1m07s \+ lemma_rollups 12s \(the last sync, 2026-12-20\)/, price.note)
    assert_match(/index 0\.3\d\d ms × 114,0\d\d \(no row-counted index write on record for oracc\)/, price.note)
    refute P.ask?(price: price, tally: 0, budget: 0)
  end

  # The replay's totals with no phase budget: of the eight, three are
  # still filed (lnb-newspapers, mitra-parallel, erab), five are not.
  def test_the_replay_files_three_of_the_eight
    filed = {
      "oracc" => P.load(ledger: oracc_ledger, slug: "oracc", rates: rates,
                        measure: measured(documents: 130_607, parse: 120, passages: 114_034)),
      "lnb-newspapers" => first_load("lnb", measure: measured(documents: 56_999, parse: 2760, passages: 1_196_901)),
      "mitra-parallel" => first_load("mitra", measure: measured(documents: 16_172, parse: 396, passages: 3_381_310)),
      "skvr" => first_load("skvr", measure: measured(documents: 89_247, parse: 167, passages: 2_000_000)),
      "erab" => first_load("erab", measure: NOT_MEASURED, passages: 2_000_000),
      "giellalt-corpus" => first_load("g", measure: measured(documents: 23_213, parse: 219, passages: 1_500_000)),
      "ud" => P.load(ledger: ud_ledger, slug: "ud", rates: rates,
                     measure: measured(documents: 142, parse: 30, passages: 84_588)),
      "vnsk" => first_load("vnsk", measure: NOT_MEASURED, passages: 500_000)
    }.select { |_, price| P.ask?(price: price, tally: 0, budget: 0) }.keys
    assert_equal %w[lnb-newspapers mitra-parallel erab], filed
  end

  # -- the other kinds ---------------------------------------------------------------

  def test_a_crawl_is_priced_by_its_remaining_and_its_pace
    lanes = [{ name: "items", remaining: 1_000, elapsed: 600.0, requests: 200, delay: 2.0 },
             { name: "pages", remaining: 100, elapsed: nil, requests: 0, delay: 5.0 },
             { name: "lost", remaining: nil, elapsed: nil, requests: nil, delay: 1.0 }]
    price = P.crawl(slug: "x", lanes: lanes)
    assert_in_delta 3_500.0, price.seconds, 0.001
    assert_equal "crawl: items 1,000 × 3.00 s/item (its last slice) + pages 100 × 5 s declared delay; 1 lane(s) " \
                 "with no remaining on record", price.note
    assert_equal 1_100, price.changes["remaining"]
    none = P.crawl(slug: "x", lanes: [lanes.last])
    assert_nil none.seconds
    assert P.ask?(price: none, tally: 0)
  end

  def test_a_crawl_never_sliced_is_priced_at_its_delay_plus_the_declared_answer_time
    lanes = [{ name: "batches", remaining: 40, elapsed: nil, requests: nil, delay: 10.0, answer: 190.0,
               listed: true }]
    price = P.crawl(slug: "x", lanes: lanes)
    assert_in_delta 8_000.0, price.seconds, 0.001
    assert_equal "crawl: batches 40 × 10 s declared delay + 190 s declared answer (the held list)", price.note
    assert P.ask?(price: price, tally: 0), "over the half-hour line: the start asks"
    sliced = P.crawl(slug: "x", lanes: [lanes.first.merge(elapsed: 400.0, requests: 2)])
    assert_in_delta 8_000.0, sliced.seconds, 0.001, "a sliced lane's own pace wins"
  end

  def test_a_command_kind_without_a_ledger_row_takes_the_slowest_rate_or_always_asks
    ledger = memory_ledger
    unpriced = P::Price.new(seconds: nil, note: "unpriced — the ledger holds no lemma timing for lat")
    none = P.command(ledger: ledger, kind: "lemma", priced: unpriced, count: 1_000)
    assert_nil none.seconds
    assert_match(/\Ano rate of this kind on record — asked whatever its size/, none.note)
    T.record!(ledger, kind: "lemma", scope: "grc", stage: "tag", seconds: 100, rows: 10_000)
    T.record!(ledger, kind: "lemma", scope: "san", stage: "tag", seconds: 300, rows: 10_000)
    slowest = P.command(ledger: ledger, kind: "lemma", priced: unpriced, count: 1_000)
    assert_in_delta 30.0, slowest.seconds, 0.001
  end
end
