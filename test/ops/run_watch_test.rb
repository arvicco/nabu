# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/run_watch"

# The watcher (Nabu::Ops::RunWatch): polls the run cards and prints one
# line per READ-state change. It only reads — every state is the cards'
# own read-time computation, driven here through the gateway's clock and
# pid-probe seams.
class RunWatchTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir("run-watch")
    @dir = File.join(@tmp, "runs")
    @clock = [Time.utc(2026, 11, 29, 12, 0, 0)]
    @alive = {}
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def cards = Nabu::Ops::RunCards.new(dir: @dir, now: -> { @clock.first }, alive: ->(pid) { @alive.fetch(pid, false) })

  def advance(seconds) = @clock[0] += seconds

  def test_the_baseline_names_live_and_queued_runs_and_keeps_history_silent
    @alive[1] = true
    done = cards.start!(kind: "rebuild", scope: "corpus", pid: 2, started_by: "owner")
    cards.finish!(done, state: "finished", exit_status: 0, result: "ok")
    live = cards.start!(kind: "crawl", scope: "wellcome", pid: 1, started_by: "owner")
    queued = cards.queue!(kind: "load", scope: "wellcome", queued_by: "crawl run X: +3 held")

    lines = Nabu::Ops::RunWatch.new(cards: cards).poll
    assert_equal 2, lines.size
    assert_equal "2026-11-29T12:00:00Z RUNNING crawl of wellcome [#{live}] — pid 1 (unpriced)", lines[0]
    assert_equal "2026-11-29T12:00:00Z QUEUED load of wellcome [#{queued}] — queued by crawl run X: +3 held; " \
                 "start: nabu runs start #{queued}", lines[1]
  end

  def test_one_line_per_change_and_none_without_one
    watcher = Nabu::Ops::RunWatch.new(cards: cards)
    assert_empty watcher.poll

    @alive[5] = true
    id = cards.start!(kind: "load", scope: "a", pid: 5, started_by: "owner", price_seconds: 60, heartbeat_every: 30)
    assert_match(/STARTED load of a \[#{id}\] — pid 5 \(priced ~1m\)\z/, watcher.poll.first)
    assert_empty watcher.poll, "no change, no line"

    advance(121)
    cards.beat!(id)
    assert_match(/OVERRUN load of a .* past 2x its price/, watcher.poll.first)
    advance(200)
    assert_match(/STALLED load of a .* heartbeat silent since 2026-11-29T12:02:01Z/, watcher.poll.first)
    assert_equal [id], watcher.alarms.map(&:id)

    cards.finish!(id, state: "finished", exit_status: 1, result: "load a failed at sync --parse-only")
    assert_match(/FINISHED load of a .* — exit 1: load a failed at sync --parse-only\z/, watcher.poll.first)
    assert_empty watcher.alarms
  end

  def test_stopping_stopped_died_and_cancelled_each_say_so
    @alive[7] = true
    @alive[8] = true
    stopped = cards.start!(kind: "crawl", scope: "a", pid: 7, started_by: "owner")
    dying = cards.start!(kind: "crawl", scope: "b", pid: 8, started_by: "owner")
    queued = cards.queue!(kind: "load", scope: "c", queued_by: "crawl")
    watcher = Nabu::Ops::RunWatch.new(cards: cards)
    watcher.poll

    cards.stopping!(stopped)
    @alive[8] = false
    cards.cancel!(queued, result: "cancelled before it started")
    lines = watcher.poll
    assert_equal 3, lines.size
    assert(lines.any? { |line| line.include?("STOPPING crawl of a") })
    assert(lines.any? do |line|
      line.include?("DIED crawl of b") && line.include?("pid 8 gone without its finish write")
    end)
    assert(lines.any? { |line| line.include?("CANCELLED load of c") })
    assert_equal [dying], watcher.alarms.map(&:id)

    cards.finish!(stopped, state: "stopped", exit_status: 0, result: "SUMMARY a: stop requested")
    cards.close_dead!(dying, result: "died — closed")
    lines = watcher.poll
    assert(lines.any? { |line| line.include?("STOPPED crawl of a") && line.end_with?("SUMMARY a: stop requested") })
    assert_empty watcher.alarms, "a closed died card no longer counts"
  end

  # -- `nabu runs changed`: the turn-start read --------------------------------

  def test_changed_against_a_marker_names_new_cards_and_moved_states_including_a_death
    @alive[1] = true
    @alive[2] = true
    steady = cards.start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    dying = cards.start!(kind: "embed", scope: "corpus", pid: 2, started_by: "loop")
    done = cards.start!(kind: "rebuild", scope: "corpus", pid: 3, started_by: "owner")
    cards.close_dead!(done, result: "closed")
    watcher = Nabu::Ops::RunWatch.new(cards: cards)
    assert_equal [steady, dying].sort, watcher.changed.map(&:id).sort, "no marker: every live or queued run"

    cards.write_mark!(states: cards.all.to_h { |card| [card.id, card.state] })
    mark = cards.read_mark
    assert_empty watcher.changed(mark: mark)

    @alive[2] = false
    advance(60)
    queued = cards.queue!(kind: "load", scope: "a", queued_by: "crawl")
    changed = watcher.changed(mark: mark)
    assert_equal [queued, dying].sort, changed.map(&:id).sort
    died = changed.find { |card| card.id == dying }
    assert_equal "DIED embed of corpus [#{dying}] — pid 2 gone without its finish write", watcher.describe(died)
  end

  def test_changed_since_a_time_names_later_events_and_every_alarm
    @alive[1] = true
    old = cards.start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    ghost = cards.start!(kind: "load", scope: "b", pid: 9, started_by: "owner")
    cutoff = @clock.first
    advance(30)
    later = cards.queue!(kind: "load", scope: "c", queued_by: "crawl")
    ids = Nabu::Ops::RunWatch.new(cards: cards).changed(since: cutoff).map(&:id)
    assert_equal [ghost, later].sort, ids.sort, "the died run's moment is unknown: it is always named"
    refute_includes ids, old
  end
end
