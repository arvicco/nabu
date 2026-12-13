# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/load_backlog"

# The UNLOADED BACKLOG of a paced source (Nabu::Ops::LoadBacklog): the
# payloads it holds now minus the payloads it held when its last load
# began — held against held, one unit, whatever grain the source's
# documents are. The held history ("marks") is read from the trickle log
# and the crawl ledger's last slices; the last load from the run ledger.
class LoadBacklogTest < Minitest::Test
  B = Nabu::Ops::LoadBacklog

  def setup
    @tmp = Dir.mktmpdir("load-backlog")
  end

  def teardown = FileUtils.rm_rf(@tmp)

  def at(hour, min = 0) = Time.utc(2026, 12, 1, hour, min)

  def mark(hour, held) = B::Mark.new(at: at(hour), held: held)

  def log(text)
    path = File.join(@tmp, "alpha.log")
    File.write(path, text)
    path
  end

  # -- marks from the trickle log ------------------------------------------------

  def test_marks_from_the_log_sum_the_lanes_latest_held_counts
    path = log(<<~LOG)
      2026-12-01T01:00:00Z START alpha/works (pid 1): held 600, remaining 0 — delay 1s/request, slice 5
        works: an indented report line, held 9, remaining 9
      2026-12-01T01:00:01Z START alpha/titles (pid 1): held 800, remaining 50 — delay 1s/request, slice 5
      2026-12-01T02:00:00Z BEAT alpha/titles #1: 10 request(s) this slice, +4 held this slice, held 804, remaining 46
      2026-12-01T03:00:00Z SLICE alpha/titles #1 [yield]: +5 held, held 805, remaining 45 (5 asked, 5 request(s) in 5s)
      2026-12-01T03:00:01Z QUEUED load of alpha (run card x) — start it with: bin/nabu runs start x
      2026-12-01T03:00:02Z SUMMARY alpha: 1 slice(s), +5 held, held 1405, remaining 45, 2h0m — stop requested
      Traceback line held 1, remaining 2
    LOG
    marks = B.marks_from_log(path).map { |each| [each.at, each.held] }
    assert_equal [[at(1), 600], [Time.utc(2026, 12, 1, 1, 0, 1), 1400], [at(2), 1404], [at(3), 1405],
                  [Time.utc(2026, 12, 1, 3, 0, 2), 1405]], marks
  end

  def test_a_missing_or_empty_log_has_no_marks
    assert_empty B.marks_from_log(File.join(@tmp, "absent.log"))
    assert_empty B.marks_from_log(log(""))
  end

  # The crawl ledger's last slices (one per lane, any route — trickle, sync,
  # rail step) are one more mark: their summed held count at the newest.
  def test_the_lanes_last_slices_are_one_mark_when_every_lane_has_one
    slices = [{ "at" => "2026-12-01T01:00:00Z", "held" => { "after" => 7 } },
              { "at" => "2026-12-01T02:00:00Z", "held" => { "after" => 5 } }]
    assert_equal [B::Mark.new(at: at(2), held: 12)], B.marks_from_slices(slices)
    assert_empty B.marks_from_slices([slices.first, nil])
    assert_empty B.marks_from_slices([])
  end

  # -- the measure ---------------------------------------------------------------

  def test_a_source_never_loaded_owes_everything_it_holds
    measure = B.measure(marks: [mark(1, 10)], held: 40, last_load_at: nil)
    assert_equal [40, 0, 40, true], [measure.held, measure.baseline, measure.unloaded, measure.exact]
    assert measure.positive?
  end

  def test_the_baseline_is_the_newest_mark_at_or_before_the_last_load_began
    marks = [mark(1, 10), mark(2, 25), mark(4, 60)]
    measure = B.measure(marks: marks, held: 70, last_load_at: at(3))
    assert_equal [25, 45, true], [measure.baseline, measure.unloaded, measure.exact]
    assert_equal at(3), measure.last_load_at
    assert_equal 0, B.measure(marks: marks, held: 70, last_load_at: at(2)).baseline - 25
  end

  # No held count is known from before the last load: the measure cannot
  # be exact, and it errs toward loading — an upper bound (all held),
  # never an under-count that would leave fetched text unloaded.
  def test_without_a_mark_before_the_last_load_the_measure_is_an_upper_bound
    measure = B.measure(marks: [mark(5, 60)], held: 70, last_load_at: at(3))
    assert_equal [0, 70, false], [measure.baseline, measure.unloaded, measure.exact]
  end

  # The roster read "unloaded ≤73,090" over a source whose 73,090 titles
  # were all loaded: the load predated every held count the box kept.
  # Without a mark, the documents the catalog holds for the source bound
  # the figure — still an upper bound, now a tight one.
  def test_without_a_mark_the_catalogs_document_count_bounds_the_upper_bound
    measure = B.measure(marks: [mark(5, 60)], held: 73_090, last_load_at: at(3), loaded: 73_090)
    assert_equal [0, false], [measure.unloaded, measure.exact]
    assert_equal "all loaded", measure.render

    partial = B.measure(marks: [], held: 70, last_load_at: at(3), loaded: 50)
    assert_equal [20, false], [partial.unloaded, partial.exact]
    assert_equal "unloaded ≤20", partial.render
    assert_equal 0, B.measure(marks: [], held: 70, last_load_at: at(3), loaded: 90).unloaded
  end

  # A mark before the load is the exact measure: the document count never
  # overrides it (documents and payloads may be different units).
  def test_a_mark_before_the_load_wins_over_the_document_count
    measure = B.measure(marks: [mark(1, 10)], held: 40, last_load_at: at(3), loaded: 40)
    assert_equal [10, 30, true], [measure.baseline, measure.unloaded, measure.exact]
    assert_equal 40, B.measure(marks: [], held: 40, last_load_at: nil, loaded: 40).unloaded, "never loaded"
  end

  def test_the_backlog_never_reads_negative_and_unknown_held_measures_nothing
    measure = B.measure(marks: [mark(1, 90)], held: 70, last_load_at: at(3))
    assert_equal 0, measure.unloaded
    refute measure.positive?
    assert_nil B.measure(marks: [], held: nil, last_load_at: at(3))
  end

  def test_the_measure_renders_for_the_roster
    assert_equal "all loaded", B.measure(marks: [mark(1, 9)], held: 9, last_load_at: at(2)).render
    assert_equal "unloaded 1,234", B.measure(marks: [mark(1, 0)], held: 1234, last_load_at: at(2)).render
    assert_equal "unloaded ≤1,234", B.measure(marks: [], held: 1234, last_load_at: at(2)).render
  end

  # -- the last load, from the run ledger -----------------------------------------

  def ledger_with(rows)
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    rows.each { |row| ledger[:runs].insert(row) }
    ledger
  end

  # Local wall-clock times, as RunRecorder writes them (Time.now).
  def run_row(slug, started, loaded, status: "succeeded", kind: "sync")
    { source_slug: slug, kind: kind, started_at: started.getlocal, loaded_at: loaded&.getlocal, status: status,
      finished_at: loaded&.getlocal }
  end

  # A load landed when its row carries loaded_at (a sync, a rebuild replay,
  # a still-open row past its load); failed and aborted ones did not. The
  # load's START is the cut: what was fetched while it ran may be missing.
  def test_the_last_load_is_the_newest_landed_load_s_start
    ledger = ledger_with([run_row("alpha", at(1), at(1, 30)),
                          run_row("alpha", at(5), at(5, 30), kind: "rebuild"),
                          run_row("alpha", at(7), nil, status: "failed"),
                          run_row("alpha", at(8), at(8, 10), status: "aborted"),
                          run_row("alpha", at(9), at(9, 10), status: "running"),
                          run_row("beta", at(10), at(10, 10))])
    assert_equal at(9), B.last_load_start(ledger, "alpha")
    assert_nil B.last_load_start(ledger, "gamma")
  ensure
    ledger&.disconnect
  end

  # The tracker the runner keeps: the log's marks at start, its own marks
  # as it goes, the ledger asked fresh at every measure.
  def test_the_tracker_measures_its_own_marks_against_a_fresh_last_load
    last = nil
    tracker = B::Tracker.new(marks: [mark(1, 10)], last_load: -> { last })
    assert_equal 30, tracker.measure(30).unloaded
    tracker.mark!(at: at(2), held: 30)
    last = at(3)
    assert_equal [30, 5], [tracker.measure(35).baseline, tracker.measure(35).unloaded]
    assert_nil B::Tracker.new(marks: [], last_load: -> { :unknown }).measure(35)
  end
end
