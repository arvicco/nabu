# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::IndexPreflight — the proportionality law's tool-side gate: a
# command about to run index work prints its stage plan with the ledger's
# times BEFORE touching the db, and refuses a predicted inline run past
# the budget unless the owner passes --accept-long.
class IndexPreflightTest < Minitest::Test
  Preflight = Nabu::IndexPreflight

  def setup
    @dir = Dir.mktmpdir("nabu-preflight")
    @ledger = Nabu::Store::Ledger.open!(File.join(@dir, "history.sqlite3"))
  end

  def teardown
    @ledger.disconnect
    FileUtils.rm_rf(@dir)
  end

  def record(scope, stage, seconds)
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: scope, stage: stage, seconds: seconds)
  end

  def test_the_plan_reads_each_index_stages_latest_ledger_time
    record("pap", "index_slice", 900)
    record("pap", "index_slice", 120)
    record("pap", "postings_swaps", 30)
    record("pap", "reflex_closure", 10)
    record("corpus", "reflex_closure", 9_999) # the retired corpus-wide closure — never planned
    record("pap", "fetch", 9_999) # not an index stage — never planned

    plan = Preflight.plan(@ledger, slug: "pap")

    assert_equal([["pap", "index_slice", 120.0], ["pap", "postings_swaps", 30.0], ["pap", "reflex_closure", 10.0]],
                 plan.stages.map { |row| [row.scope, row.stage, row.seconds] })
    assert_in_delta 160.0, plan.total
  end

  def test_a_source_without_history_plans_nothing
    plan = Preflight.plan(@ledger, slug: "fresh")

    assert_empty plan.stages
    assert_nil plan.total
    assert_empty Preflight.lines(plan)
  end

  def test_the_plan_lines_name_every_stage_and_the_total
    record("pap", "index_slice", 1_200)
    record("pap", "fts_merge", 300)
    lines = Preflight.lines(Preflight.plan(@ledger, slug: "pap"))

    assert_match(/index preflight: pap — predicted inline index work ~25m/, lines.first)
    assert(lines.any? { |line| line.include?("index_slice") && line.include?("20m") })
    assert(lines.any? { |line| line.include?("fts_merge") && line.include?("5m") })
  end

  # A sync's slice size is set by its parse: the sync preflight never
  # quotes the slice's last run as this run's price. It prices the index
  # write unit (the measured fit) over the rows this source's last
  # comparable runs wrote, and says that is its basis.
  def test_a_sync_plan_prices_its_index_unit_from_the_rows_its_last_runs_wrote
    rowed("pap", "fts_append", 34, rows: 5_000)
    record("pap", "index_slice", 34)
    record("pap", "fts_merge", 6)
    lines = Preflight.lines(Preflight.plan(@ledger, slug: "pap", until_parsed: true))

    assert_match(/\Aindex preflight: pap — inline index work priced before the parse from the rows its last runs wrote/,
                 lines.first)
    assert_match(/~40\.0s in all:\z/, lines.first)
    refute(lines.any? { |line| line.include?("index_slice") }, "the unit contains the slice: #{lines.inspect}")
    assert(lines.any? do |line|
      line.include?("fts_append (pap): 34.0s — ~34.0s for the 5,000 rows its last run wrote (one rated fts_append run")
    end, lines.inspect)
    assert(lines.any? { |line| line.include?("fts_merge (pap): 6.0s — last run, not scaled") }, lines.inspect)
  end

  # The refresh of perseus-latin, 2026-12-26: its last runs rewrote 9,363
  # and 7,697 rows; the measured fit over every rated rewrite prices that
  # index step BEFORE the load, as a range over those rows — seconds,
  # never the 919 minutes the latest run's ratio implied.
  def test_a_refresh_prices_its_index_step_as_a_range_over_its_last_runs_rows
    [["usep", 4, 28.66], ["first1k-greek", 48, 27.09], ["sii-clean", 7_131, 33.90],
     ["papyri-ddbdp", 13_382, 41.65], ["tipitaka-lk", 28_026, 52.27]].each do |scope, rows, seconds|
      rowed(scope, "fts_rewrite", seconds, rows: rows)
    end
    rowed("perseus-latin", "fts_rewrite", 34.0, rows: 9_363, at: Time.now - 86_400)
    rowed("perseus-latin", "fts_rewrite", 99.2, rows: 7_697)
    record("perseus-latin", "index_slice", 99.0)
    plan = Preflight.plan(@ledger, slug: "perseus-latin", until_parsed: true)
    unit = plan.stages.find { |stage| stage.stage == "fts_rewrite" }

    assert_operator unit.seconds, :<, 120
    assert_match(/\A~\d+\.\ds–~\d+\.\ds for the 7,697–9,363 rows its last 2 runs wrote \(fit over 7 fts_rewrite runs: /,
                 unit.basis)
    assert_match(/this run's own rows are set by its parse/, unit.basis)
    assert_nil Preflight.check!(plan, accept_long: false)
  end

  def rowed(scope, stage, seconds, rows:, at: Time.now)
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: scope, stage: stage, seconds: seconds, rows: rows,
                                               at: at)
  end

  # The oracc refusal of 2026-12-23: the sync preflight refused `sync
  # oracc --parse-only` on its slice's last timing — 32m16s, a whole-slice
  # rewrite of 2026-09-26 that recorded no rows written — though the index
  # now writes document by document. A slice timing with no row-counted
  # write beside it is no figure: planned at zero, said so, never refused.
  def test_a_slice_timing_with_no_rows_written_beside_it_is_no_price
    september = Time.new(2026, 9, 26, 13, 1, 58)
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: "oracc", stage: "index_slice", seconds: 1936.4,
                                               at: september)
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: "oracc", stage: "postings_swaps", seconds: 0.7,
                                               at: september)
    rowed("other", "fts_append", 600, rows: 3_000_000, at: september) # another source's write is not beside it
    plan = Preflight.plan(@ledger, slug: "oracc", until_parsed: true)

    assert_in_delta 0.7, plan.total
    assert_nil Preflight.check!(plan, accept_long: false), "a September figure never refuses the sync"
    lines = Preflight.lines(plan)
    assert(lines.any? do |line|
      line.include?("index_slice (oracc): 0.0s — not priced — its last timing (32m16s, 2026-09-26) recorded no rows " \
                    "written (an older write grain); this run's rows are unknown until parsed")
    end, lines.inspect)
  end

  def test_a_sync_plan_past_the_budget_refuses_on_its_priced_unit_said_so
    rowed("pap", "fts_rewrite", 16 * 60, rows: 2_000_000)
    record("pap", "index_slice", 16 * 60)
    plan = Preflight.plan(@ledger, slug: "pap", until_parsed: true)

    error = assert_raises(Preflight::Refused) { Preflight.check!(plan, accept_long: false) }
    assert_match(/pap's inline index work priced from the rows its last runs wrote /, error.message)
    assert_match(/\(this run's own are set by its parse\) /, error.message)
    assert_match(/\(~16m00s\) exceeds/, error.message)
  end

  def test_a_run_past_the_budget_is_refused_without_accept_long
    record("pap", "index_slice", 16 * 60)
    plan = Preflight.plan(@ledger, slug: "pap")

    error = assert_raises(Preflight::Refused) { Preflight.check!(plan, accept_long: false) }
    assert_match(/exceeds the 15m00s inline budget/, error.message)
    assert_match(/--accept-long/, error.message)
    assert_match(/between phases/, error.message)
  end

  def test_accept_long_lets_the_long_run_through
    record("pap", "index_slice", 16 * 60)

    assert_nil Preflight.check!(Preflight.plan(@ledger, slug: "pap"), accept_long: true)
  end

  def test_a_run_inside_the_budget_passes
    record("pap", "index_slice", 14 * 60)

    assert_nil Preflight.check!(Preflight.plan(@ledger, slug: "pap"), accept_long: false)
  end

  def test_a_nil_ledger_plans_nothing
    assert_empty Preflight.plan(nil, slug: "pap").stages
  end

  # -- the predicted shadow build (delta-engaged is not delta-priced) -------
  # The refresh's slices are the delta; a shadow build past the in-place
  # budget is the whole index. The gate prices the forecast shadow as its
  # own stage so the watcher's deadline covers slices + shadow together,
  # and refuses up front when the deadline cannot.

  def shadow(scope: "corpus", slugs: %w[ndl wellcome], rows: 95_000_000)
    Nabu::Store::Indexer::ShadowForecast.new(scope: scope, slugs: slugs, rows: rows)
  end

  def record_rows(scope, stage, seconds, rows)
    Nabu::Store::StageTimings.record!(@ledger, kind: "sync", scope: scope, stage: stage, seconds: seconds,
                                               rows: rows)
  end

  def history_path = File.join(@dir, "history.sqlite3")

  def gate(slugs: %w[ndl wellcome], shadows: [shadow], accept_long: false, deadline: nil, heal: false,
           attended: false)
    out = StringIO.new
    priced = Preflight.gate!(history_path: history_path, slugs: slugs, accept_long: accept_long, out: out,
                             shadows: shadows, deadline_minutes: deadline, heal: heal, attended: attended)
    [priced, out.string]
  end

  # The incident's ledger: the slices price ~13m; the last wave's shadow
  # build took an hour. Before the forecast, the deadline saw only the 13m.
  def plant_the_incident_ledger
    record("ndl", "index_slice", 748)
    record("wellcome", "index_slice", 35)
    record("corpus", "fts_shadow", 3_600)
  end

  def test_an_unledgered_shadow_left_the_estimate_blind_and_the_forecast_prices_it
    plant_the_incident_ledger
    slices = Nabu::IndexWatcher.ledger_estimate(@ledger, kind: "sync", scopes: %w[ndl wellcome corpus],
                                                         stages: Nabu::IndexWatcher::REFRESH_STAGES)

    assert_operator slices, :<, 3_600, "the slice-only estimate misses the hour-long shadow (the incident)"
    priced, out = gate(accept_long: true)

    assert_equal([["corpus", "fts_shadow", 3_600.0]], priced.map { |row| [row.scope, row.stage, row.seconds] })
    assert_operator slices + priced.sum(&:seconds), :>=, 748 + 35 + 3_600, "the estimate prices the shadow"
    assert_match(/fts_shadow \(corpus — ndl \+ wellcome\).*~95,000,000 rows.*60m00s/, out)
  end

  def test_the_shadow_price_scales_with_the_recorded_row_count
    record_rows("ndl", "fts_shadow", 1_800, 50_000_000) # any scope: the cost is the shadow's size

    priced, = gate(accept_long: true)

    assert_in_delta 3_420.0, priced.first.seconds
    assert priced.first.ledgered
    assert_match(/last run 30m00s over 50,000,000 rows; scaled for 95,000,000/, priced.first.basis)
  end

  def test_an_unpriced_shadow_takes_the_conservative_floor_from_its_size
    priced, = gate(accept_long: true, shadows: [shadow(rows: 1_500_000)])

    assert_in_delta 1_500_000.0 / Preflight::SHADOW_FLOOR_ROWS_PER_SECOND, priced.first.seconds
    refute priced.first.ledgered
  end

  # With no estimate-based kill, a missing price protects nothing: an
  # UNPRICED shadow inside the budget (its conservative floor counted)
  # proceeds, the shadow line saying it is unpriced.
  def test_an_unpriced_shadow_inside_the_budget_proceeds_saying_so
    priced, out = gate(shadows: [shadow(rows: 1_500_000)])

    assert_equal 1, priced.size
    refute priced.first.ledgered
    assert_match(/predicted fts_shadow \(corpus — ndl \+ wellcome\).*UNPRICED — no fts_shadow row/, out)
  end

  # The space preflight runs for a forecast shadow — after the prices
  # print, whatever --accept-long says — and only for one.
  def test_a_forecast_shadow_runs_the_space_preflight_even_when_accepted
    short = -> { raise Nabu::Ops::SpaceForecast::Short, "disk: the whole-index shadow needs ≈ 8.0 GiB" }
    out = StringIO.new
    error = assert_raises(Nabu::Ops::SpaceForecast::Short) do
      Preflight.gate!(history_path: history_path, slugs: %w[ndl], accept_long: true, out: out,
                      shadows: [shadow(rows: 1_000)], space: short)
    end
    assert_match(/needs ≈ 8\.0 GiB/, error.message)
    assert_match(/predicted fts_shadow/, out.string, "the price prints before the refusal")

    called = false
    Preflight.gate!(history_path: history_path, slugs: %w[ndl], accept_long: true, out: StringIO.new,
                    shadows: [], space: -> { called = true })
    refute called, "no whole-index pass, no space check"
  end

  def test_an_unpriced_shadow_past_the_budget_refuses_like_any_long_run
    error = assert_raises(Preflight::Refused) { gate(shadows: [shadow(rows: 95_000_000)]) }

    assert_match(/UNPRICED/, error.message)
    assert_match(/past the 15m00s inline budget, so refusing to start\. Proceed with --accept-long\z/,
                 error.message)
  end

  def test_a_priced_shadow_past_the_budget_refuses_naming_the_stage_and_the_flags
    plant_the_incident_ledger

    error = assert_raises(Preflight::Refused) { gate }
    assert_match(/stage fts_shadow/, error.message)
    assert_match(/priced ~60m00s/, error.message)
    assert_match(/predicted total with the slices ~73m03s/, error.message)
    assert_match(/past the 15m00s inline budget/, error.message)
    assert_match(/Proceed with --accept-long\z/, error.message)
    refute_match(/--deadline/, error.message, "a refusal never suggests a wall-clock kill")
  end

  def test_an_explicit_deadline_that_cannot_cover_the_priced_total_refuses_even_with_accept_long
    plant_the_incident_ledger

    error = assert_raises(Preflight::Refused) { gate(accept_long: true, deadline: 60) }
    assert_match(/--deadline 60 cannot cover it/, error.message)
    assert_match(/Proceed without --deadline \(the index watcher then kills only a stalled writer\)\z/,
                 error.message)
    error = assert_raises(Preflight::Refused) { gate(deadline: 60) }
    assert_match(/Proceed without --deadline .* and with --accept-long\z/, error.message)
  end

  # The margined boundary (COVER_MARGIN): a deadline above the priced
  # total but under 1.25x of it is no cover — the 75m-vs-73m33s kill.
  # Here the total is 73m03s, so the minimum is ceil(91.3) = 92 minutes.
  def test_a_deadline_above_the_total_but_under_the_cover_margin_is_refused
    plant_the_incident_ledger

    error = assert_raises(Preflight::Refused) { gate(accept_long: true, deadline: 75) }
    assert_match(/--deadline 75 cannot cover it \(under the 92-minute minimum, 1.25x the priced total/, error.message)
    assert_raises(Preflight::Refused) { gate(accept_long: true, deadline: 91) }
    assert_equal 1, gate(accept_long: true, deadline: 92).first.size, "the margined minimum itself covers"
  end

  def test_a_covering_deadline_or_zero_proceeds_with_accept_long
    plant_the_incident_ledger

    assert_equal 1, gate(accept_long: true, deadline: 200).first.size
    assert_equal 1, gate(accept_long: true, deadline: 0).first.size
  end

  def test_a_small_priced_shadow_inside_the_budget_passes_without_flags
    record("ndl", "index_slice", 60)
    record("corpus", "fts_shadow", 120)

    assert_equal 1, gate.first.size
    assert_equal 1, gate(deadline: 10).first.size, "a covering explicit deadline needs no --accept-long"
  end

  def test_no_forecast_leaves_the_gate_as_it_was
    record("ndl", "index_slice", 60)

    priced, out = gate(shadows: [])
    assert_empty priced
    refute_match(/fts_shadow/, out)
  end

  # -- the full-rebuild fallback (a not-incremental-ready fulltext) ---------
  # A refresh against a fulltext missing a table (or predating its shape)
  # falls back to Indexer.rebuild! — the whole index, ~4h on the live
  # corpus. The gate prices it from the rebuild's measured corpus index
  # stages (Eta.for_stages over Rebuild::INDEX_ETA_STAGES), announces it,
  # and refuses it past the budget like any long inline run.

  def record_rebuild(stage, seconds)
    Nabu::Store::StageTimings.record!(@ledger, kind: "rebuild", scope: "corpus", stage: stage, seconds: seconds)
  end

  def fallback_gate(accept_long: false, deadline: nil, slugs: %w[ndl])
    out = StringIO.new
    priced = Preflight.gate!(history_path: history_path, slugs: slugs, accept_long: accept_long, out: out,
                             deadline_minutes: deadline, fallback: true)
    [priced, out.string]
  end

  def test_the_fallback_is_priced_from_the_rebuilds_corpus_index_stages
    record_rebuild("fts_lemma", 9_000)
    record_rebuild("trigram", 6_180)
    record_rebuild("load", 99_999) # not an index stage — never summed

    priced, out = fallback_gate(accept_long: true)

    assert_equal([["corpus", "index_rebuild", 15_180.0]], priced.map { |row| [row.scope, row.stage, row.seconds] })
    assert priced.first.ledgered
    assert_match(/index preflight: predicted index_rebuild \(corpus\) — the fulltext index is not incremental-ready/,
                 out)
    assert_match(/FULL index rebuild.*~253m00s/, out)
  end

  def test_a_priced_fallback_past_the_budget_refuses_naming_the_flags
    record_rebuild("fts_lemma", 15_180)

    error = assert_raises(Preflight::Refused) { fallback_gate }
    assert_match(/FULL index rebuild/, error.message)
    assert_match(/priced ~253m00s/, error.message)
    assert_match(/past the 15m00s inline budget/, error.message)
    assert_match(/Proceed with --accept-long — or schedule it as an owner-fired rebuild\z/, error.message)
    refute_match(/--deadline/, error.message)
  end

  def test_an_explicit_deadline_that_cannot_cover_the_fallback_refuses_even_with_accept_long
    record_rebuild("fts_lemma", 15_180)

    error = assert_raises(Preflight::Refused) { fallback_gate(accept_long: true, deadline: 60) }
    assert_match(/--deadline 60 cannot cover it/, error.message)
    assert_match(/Proceed without --deadline \(the index watcher then kills only a stalled writer\)/, error.message)
    assert_equal 1, fallback_gate(accept_long: true, deadline: 0).first.size
    assert_equal 1, fallback_gate(accept_long: true, deadline: 400).first.size
  end

  def test_an_unledgered_fallback_announces_a_first_run_and_proceeds
    priced, out = fallback_gate

    assert_equal 1, priced.size
    refute priced.first.ledgered
    assert_in_delta 0.0, priced.first.seconds
    assert_match(/index_rebuild \(corpus\).*first run — no estimate/, out)
  end

  def test_a_small_priced_fallback_inside_the_budget_passes_without_flags
    record_rebuild("fts_lemma", 60)

    priced, out = fallback_gate
    assert_equal 1, priced.size
    assert_match(/index_rebuild/, out)
  end

  # -- the write unit priced by its rows -------------------------------------
  # The plan used to repeat each stage's LAST run: e-rara's refresh priced
  # its slice at 4m06s (the last run, over 1,072,513 rows) while the run
  # it fronted wrote 3,446,025 rows and deleted 798,687 — the watcher's
  # 15-minute deadline (2.5x the estimate, floored) killed it inside the
  # stage. The classifier's forecast (Indexer.fts_write_forecasts) names
  # the unit and its rows; the gate prices the unit by them.

  def write(path, written:, deleted: 0)
    Nabu::Store::Indexer::FtsWritePath.new(path: path, written: written, deleted: deleted, forecast: nil)
  end

  def write_gate(writes, slugs: %w[e-rara], accept_long: true, shadows: [])
    out = StringIO.new
    priced = Preflight.gate!(history_path: history_path, slugs: slugs, accept_long: accept_long, out: out,
                             shadows: shadows, writes: writes)
    [priced, out.string]
  end

  # The e-rara ledger as it stood: the slice's last run, and the rated
  # rewrite rows (the biggest one prices the per-row cost).
  def plant_the_erara_ledger
    record("e-rara", "index_slice", 246.1)
    record("e-rara", "postings_swaps", 0.0)
    record_rows("e-rara", "fts_rewrite", 104.7, 380_503)
    record_rows("e-rara", "fts_rewrite", 246.1, 1_072_513)
    record_rows("small", "fts_rewrite", 20.0, 3_713) # tiny runs carry the fixed tail — never the rate
  end

  def test_the_rewrite_unit_is_priced_by_the_rows_it_touches
    plant_the_erara_ledger
    priced, out = write_gate({ "e-rara" => write(:rewrite, written: 3_446_025, deleted: 798_687) })
    unit = priced.find { |stage| stage.stage == "fts_rewrite" }

    assert_in_delta 246.1 * (3_446_025 + 798_687) / 1_072_513.0, unit.seconds, 0.01,
                    "~16m14s, not the 4m06s last run"
    assert unit.ledgered
    assert_match(/scaled for 4,244,712 rows/, unit.basis)
    assert_match(/index preflight: e-rara — predicted inline index work ~16m1\ds/, out)
    assert_match(/fts_rewrite \(e-rara\): 16m1\ds — .*scaled for 4,244,712 rows/, out)
    refute_match(/index_slice/, out, "the unit contains the slice stage — never counted twice")
    assert_match(/postings_swaps \(e-rara\): 0\.0s — last run, not scaled/, out)
  end

  def test_a_scaled_unit_past_the_budget_refuses_without_accept_long
    plant_the_erara_ledger
    error = assert_raises(Preflight::Refused) do
      write_gate({ "e-rara" => write(:rewrite, written: 3_446_025, deleted: 798_687) }, accept_long: false)
    end
    assert_match(/e-rara's predicted inline index work \(~16m1\ds\) exceeds the 15m00s inline budget/, error.message)
  end

  def test_an_append_is_priced_at_the_rated_append_pace
    record_rows("adl", "fts_append", 33.0, 520_701)
    priced, = write_gate({ "wellcome" => write(:append, written: 4_809_127) }, slugs: %w[wellcome])
    unit = priced.find { |stage| stage.stage == "fts_append" }

    assert_in_delta 33.0 * 4_809_127 / 520_701.0, unit.seconds, 0.01
    assert_equal "wellcome", unit.scope
  end

  def test_a_unit_with_no_rated_row_says_it_cannot_be_scaled_and_takes_the_floor
    record("wellcome", "index_slice", 43.4) # the last run: never offered as the price
    priced, out = write_gate({ "wellcome" => write(:append, written: 4_809_127) }, slugs: %w[wellcome])
    unit = priced.find { |stage| stage.stage == "fts_append" }

    refute unit.ledgered
    assert_in_delta 4_809_127.0 / Preflight::SHADOW_FLOOR_ROWS_PER_SECOND, unit.seconds
    assert_match(/UNPRICED — no rated fts_append row in the ledger, so the rows cannot be scaled; conservative floor/,
                 unit.basis)
    assert_match(/fts_append \(wellcome\): 5m2\ds — UNPRICED/, out)
  end

  # A shadow-classified write is priced by the shadow stage (above); its
  # in-place remainder keeps the slice's last run, labeled as such.
  def test_a_shadow_write_prices_no_unit
    record("wellcome", "index_slice", 365)
    priced, out = write_gate({ "wellcome" => write(:shadow, written: 5_939_759, deleted: 1_130_632) },
                             slugs: %w[wellcome])

    assert_empty(priced.reject { |stage| stage.stage == Preflight::SHADOW_STAGE })
    assert_match(/index_slice \(wellcome\): 6m05s — last run, not scaled/, out)
  end

  # The watcher's estimate (and so its kill deadline) is the priced plan:
  # the scaled unit replaces its scope's last-run slice stage.
  def test_the_refresh_estimate_carries_the_scaled_unit
    plant_the_erara_ledger
    priced, = write_gate({ "e-rara" => write(:rewrite, written: 3_446_025, deleted: 798_687) })
    estimate = Preflight.refresh_estimate(@ledger, scopes: %w[e-rara corpus], priced: priced)

    assert_in_delta 246.1 * 4_244_712 / 1_072_513.0, estimate, 0.01
    assert_operator estimate, :>, 15 * 60, "the estimate now prices the run it fronts (~16m, not the 4m last run)"
    assert_in_delta 246.1, Preflight.refresh_estimate(@ledger, scopes: %w[e-rara corpus], priced: []), 0.01,
                    "without a forecast the ledger's last runs, as before"
  end

  # -- the heal: never refused for length -----------------------------------

  # A dead index step's failure line names `bin/nabu index refresh SLUG`;
  # over its pending slice that command must run as typed — the price
  # prints, the length never refuses.
  def test_a_heal_prints_its_price_but_is_never_refused_for_length
    plant_the_incident_ledger
    assert_raises(Preflight::Refused) { gate }

    priced, out = gate(heal: true)
    assert_equal ["fts_shadow"], priced.map(&:stage)
    assert_match(/fts_shadow \(corpus — ndl \+ wellcome\).*60m00s/, out, "the price still prints")
    assert_match(/index preflight: heal — ndl, wellcome pending .* never refused for length/, out)
  end

  def test_a_heal_with_a_long_unpriced_shadow_proceeds
    assert_raises(Preflight::Refused) { gate(slugs: %w[ndl], shadows: [shadow(slugs: %w[ndl])]) }
    priced, = gate(slugs: %w[ndl], shadows: [shadow(slugs: %w[ndl])], heal: true)
    refute(priced.find { |stage| stage.stage == "fts_shadow" }.ledgered, "the unpriced shadow is not a refusal")
  end

  # The operator's own typed --deadline still refuses when it would kill
  # the heal inside its stage: their flag, their wall clock.
  def test_a_heal_still_refuses_a_typed_deadline_that_cannot_cover_it
    plant_the_incident_ledger
    error = assert_raises(Preflight::Refused) { gate(heal: true, deadline: 30) }
    assert_match(/--deadline 30 cannot cover it/, error.message)
  end

  # -- attended: a person at the terminal is not refused for length ---------

  def test_an_attended_long_run_prints_one_line_and_proceeds
    plant_the_incident_ledger
    priced, out = gate(attended: true)

    assert_equal ["fts_shadow"], priced.map(&:stage)
    assert_match(/fts_shadow \(corpus — ndl \+ wellcome\).*60m00s/, out, "the price prints")
    assert_match(/index preflight: longer than the 15m00s inline budget — running; Ctrl-C stops it and /, out)
    assert_match(%r{`bin/nabu index refresh ndl wellcome` continues}, out)
  end

  def test_an_unattended_long_run_is_still_refused
    plant_the_incident_ledger
    assert_raises(Preflight::Refused) { gate(attended: false) }
  end

  def test_an_attended_plan_past_the_budget_proceeds_and_a_short_one_says_nothing
    record("ndl", "index_slice", 16 * 60)
    _, out = gate(slugs: %w[ndl], shadows: [], attended: true)
    assert_match(/longer than the 15m00s inline budget — running/, out)

    record("ndl", "index_slice", 60)
    _, out = gate(slugs: %w[ndl], shadows: [], attended: true)
    refute_match(/longer than/, out)
  end

  def test_attended_still_refuses_a_typed_deadline_that_cannot_cover_it
    plant_the_incident_ledger
    error = assert_raises(Preflight::Refused) { gate(attended: true, deadline: 30) }
    assert_match(/--deadline 30 cannot cover it/, error.message)
  end

  def test_attended_means_stdin_and_stderr_both_a_terminal
    tty = Struct.new(:tty?)
    assert Preflight.attended?(stdin: tty.new(true), stderr: tty.new(true))
    refute Preflight.attended?(stdin: tty.new(false), stderr: tty.new(true)), "a script's piped stdin"
    refute Preflight.attended?(stdin: tty.new(true), stderr: tty.new(false)), "stderr to a log"
  end
end
