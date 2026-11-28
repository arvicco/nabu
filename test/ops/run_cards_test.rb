# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"

# The run-card gateway (Nabu::Ops::RunCards): one small JSON file per run under
# local/runs/, written only here. The reader computes the state a card
# cannot record about itself — a running card whose pid is gone reads
# "died", a live one whose declared heartbeat went silent reads "stalled".
class RunCardsTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir("run-cards")
    @dir = File.join(@tmp, "local", "runs")
    @now = Time.utc(2026, 11, 20, 12, 0, 0)
    @alive = {}
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def cards(now: @now)
    Nabu::Ops::RunCards.new(dir: @dir, now: -> { now }, alive: ->(pid) { @alive.fetch(pid, false) })
  end

  def test_the_directory_sits_under_the_instance_folder
    assert_equal File.join(@tmp, "local", "runs"), Nabu::Ops::RunCards.dir(File.join(@tmp, "local"))
  end

  def test_start_writes_one_card_with_every_field
    @alive[42] = true
    id = cards.start!(kind: "crawl", scope: "wellcome", pid: 42, log: "/x/wellcome.log", started_by: "owner",
                      price_seconds: 3600.0, price_note: "pace x remaining", heartbeat_every: 120)

    files = Dir.children(@dir)
    assert_equal ["#{id}.json"], files
    assert_match(/\A20261120T120000Z-crawl-wellcome-42\z/, id)
    data = JSON.parse(File.read(File.join(@dir, files.first)))
    assert_equal 1, data["format"]
    assert_equal({ "id" => id, "kind" => "crawl", "scope" => "wellcome", "pid" => 42, "state" => "running",
                   "started_at" => "2026-11-20T12:00:00Z", "heartbeat_at" => "2026-11-20T12:00:00Z",
                   "finished_at" => nil, "log" => "/x/wellcome.log", "price_seconds" => 3600.0,
                   "price_note" => "pace x remaining", "started_by" => "owner", "exit_status" => nil,
                   "result" => nil, "heartbeat_every" => 120 },
                 data.except("format"))
    assert_empty Dir.glob(File.join(@dir, "*.tmp")), "the write is tmp + rename, nothing left behind"
  end

  def test_beat_and_finish_rewrite_the_card
    @alive[42] = true
    id = cards.start!(kind: "rebuild", scope: "corpus", pid: 42, started_by: "owner")
    cards(now: @now + 60).beat!(id)
    card = cards(now: @now + 60).find(id)
    assert_equal Time.utc(2026, 11, 20, 12, 1, 0), card.heartbeat_at
    assert_equal "running", card.state

    cards(now: @now + 120).finish!(id, state: "finished", exit_status: 0, result: "rebuild COMPLETED")
    card = cards.find(id)
    assert_equal "finished", card.state
    assert_equal 0, card.exit_status
    assert_equal "rebuild COMPLETED", card.result
    assert_equal Time.utc(2026, 11, 20, 12, 2, 0), card.finished_at
    refute card.live?
  end

  def test_a_running_card_whose_pid_is_gone_reads_died
    @alive[42] = true
    id = cards.start!(kind: "crawl", scope: "wellcome", pid: 42, started_by: "owner")
    @alive[42] = false

    card = cards.find(id)
    assert_equal "died", card.state
    assert_equal "running", card.recorded_state
    refute card.live?
  end

  def test_a_live_card_silent_past_its_declared_heartbeat_reads_stalled
    @alive[42] = true
    id = cards.start!(kind: "crawl", scope: "wellcome", pid: 42, started_by: "owner", heartbeat_every: 60)
    window = 60 * Nabu::Ops::RunCards::STALL_FACTOR

    assert_equal "running", cards(now: @now + window).find(id).state
    card = cards(now: @now + window + 1).find(id)
    assert_equal "stalled", card.state
    assert card.live?, "a stalled run still holds its process"
  end

  def test_a_card_without_a_declared_heartbeat_never_reads_stalled
    @alive[42] = true
    id = cards.start!(kind: "rebuild", scope: "corpus", pid: 42, started_by: "owner")
    assert_equal "running", cards(now: @now + 86_400).find(id).state
  end

  def test_all_lists_live_runs_first_then_the_rest_newest_first
    @alive[1] = true
    @alive[3] = true
    older = cards(now: @now - 7200).start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    done = cards(now: @now - 3600).start!(kind: "rebuild", scope: "corpus", pid: 2, started_by: "owner")
    cards.finish!(done, state: "finished", exit_status: 0, result: "ok")
    newest = cards.start!(kind: "crawl", scope: "b", pid: 3, started_by: "loop")

    assert_equal [newest, older, done], cards.all.map(&:id)
    assert_equal [newest, older], cards.live.map(&:id)
  end

  def test_find_takes_a_unique_prefix_and_refuses_an_ambiguous_one
    a = cards.start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    cards.start!(kind: "crawl", scope: "b", pid: 2, started_by: "owner")

    assert_equal a, cards.find("20261120T120000Z-crawl-a").id
    assert_nil cards.find("nothing-like-this")
    error = assert_raises(Nabu::Ops::RunCards::Error) { cards.find("20261120T120000Z-crawl") }
    assert_match(/2 run cards match/, error.message)
  end

  def test_an_absent_directory_reads_empty_and_creates_nothing
    assert_empty cards.all
    refute File.exist?(@dir)
  end

  def test_an_unreadable_card_is_skipped_and_counted
    cards.start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    File.write(File.join(@dir, "broken.json"), "{not json")
    reader = cards
    assert_equal 1, reader.all.size
    assert_equal [File.join(@dir, "broken.json")], reader.unreadable
  end

  def test_the_writer_refuses_an_unknown_state_starter_or_kind
    assert_raises(ArgumentError) { cards.start!(kind: "crawl", scope: "a", pid: 1, started_by: "robot") }
    assert_raises(ArgumentError) { cards.start!(kind: "teleport", scope: "a", pid: 1, started_by: "owner") }
    id = cards.start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    assert_raises(ArgumentError) { cards.finish!(id, state: "died", exit_status: 1, result: "x") }
  end

  def test_a_filesystem_failure_surfaces_as_the_gateway_s_named_error
    File.write(File.join(@tmp, "local"), "a file where the directory should be")
    error = assert_raises(Nabu::Ops::RunCards::Error) do
      cards.start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    end
    assert_match(/run card/, error.message)
  end

  def test_started_by_reads_the_declared_starter_and_defaults_to_the_owner
    assert_equal "owner", Nabu::Ops::RunCards.started_by(env: {})
    assert_equal "loop", Nabu::Ops::RunCards.started_by(env: { "NABU_RUN_BY" => "loop" })
    assert_equal "owner", Nabu::Ops::RunCards.started_by(env: { "NABU_RUN_BY" => "someone" })
  end

  # -- the never-fail recorder -------------------------------------------------

  def test_the_recorder_writes_through_and_throttles_beats
    @alive[42] = true
    clock = [@now]
    store = Nabu::Ops::RunCards.new(dir: @dir, now: -> { clock.first }, alive: ->(_) { true })
    warnings = []
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: store, warn: ->(line) { warnings << line })
    recorder.start!(kind: "crawl", scope: "a", pid: 42, started_by: "owner", heartbeat_every: 60)

    clock[0] = @now + 30
    recorder.beat!
    assert_equal @now, store.find(recorder.id).heartbeat_at, "inside the heartbeat interval: no write"
    clock[0] = @now + 61
    recorder.beat!
    assert_equal @now + 61, store.find(recorder.id).heartbeat_at

    recorder.finish!(state: "stopped", exit_status: 0, result: "stop requested")
    assert_equal "stopped", store.find(recorder.id).state
    assert_empty warnings
  end

  def test_the_recorder_never_raises_and_warns_once
    File.write(File.join(@tmp, "local"), "not a directory")
    warnings = []
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(line) { warnings << line })

    assert_nil recorder.start!(kind: "crawl", scope: "a", pid: 1, started_by: "owner")
    recorder.beat!
    recorder.finish!(state: "finished", exit_status: 0, result: "x")
    assert_equal 1, warnings.size, "one line, not one per verb"
    assert_match(/\Arun card: could not write/, warnings.first)
  end
end
