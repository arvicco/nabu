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

  # The owner only at a terminal; everything else is the loop. The
  # variable only lowers: "loop" declares the loop at a terminal, and no
  # value makes a command without a terminal the owner's.
  def test_started_by_is_the_owner_only_at_a_terminal_and_the_variable_only_lowers
    at_terminal = -> { true }
    no_terminal = -> { false }
    assert_equal "owner", Nabu::Ops::RunCards.started_by(env: {}, terminal: at_terminal)
    assert_equal "loop", Nabu::Ops::RunCards.started_by(env: {}, terminal: no_terminal)
    assert_equal "loop", Nabu::Ops::RunCards.started_by(env: { "NABU_RUN_BY" => "loop" }, terminal: at_terminal)
    assert_equal "loop", Nabu::Ops::RunCards.started_by(env: { "NABU_RUN_BY" => "owner" }, terminal: no_terminal),
                 "the variable never raises a command without a terminal to the owner"
    assert_equal "owner", Nabu::Ops::RunCards.started_by(env: { "NABU_RUN_BY" => "someone" }, terminal: at_terminal)
  end

  # The default probe is the suite's own (test_helper), never the real
  # standard input; the class's probe is what started_by reads by default.
  def test_started_by_reads_the_injected_probe_by_default
    original = Nabu::Ops::RunCards.terminal_probe
    Nabu::Ops::RunCards.terminal_probe = -> { false }
    assert_equal "loop", Nabu::Ops::RunCards.started_by(env: {})
    Nabu::Ops::RunCards.terminal_probe = -> { true }
    assert_equal "owner", Nabu::Ops::RunCards.started_by(env: {})
  ensure
    Nabu::Ops::RunCards.terminal_probe = original
  end

  # -- overrun, queued, stopping, cancelled, closed-died ----------------------

  def test_a_live_run_past_twice_its_price_reads_overrun_and_an_unpriced_one_never_does
    @alive[42] = true
    priced = cards.start!(kind: "rebuild", scope: "corpus", pid: 42, started_by: "owner", price_seconds: 600)
    unpriced = cards.start!(kind: "crawl", scope: "a", pid: 42, started_by: "owner")
    limit = 600 * Nabu::Ops::RunCards::OVERRUN_FACTOR

    assert_equal "running", cards(now: @now + limit).find(priced).state
    card = cards(now: @now + limit + 1).find(priced)
    assert_equal "overrun", card.state
    assert card.live?, "an overrun run still holds its process"
    assert_equal "running", cards(now: @now + (86_400 * 30)).find(unpriced).state
    @alive[42] = false
    assert_equal "died", cards(now: @now + limit + 1).find(priced).state, "a gone pid reads died, overrun or not"
  end

  def test_stalled_wins_over_overrun
    @alive[42] = true
    id = cards.start!(kind: "load", scope: "a", pid: 42, started_by: "owner", price_seconds: 10, heartbeat_every: 10)
    assert_equal "stalled", cards(now: @now + 3600).find(id).state
  end

  def test_a_queued_card_has_no_process_lists_in_its_own_group_and_is_not_live
    @alive[1] = true
    done = cards(now: @now - 60).start!(kind: "crawl", scope: "a", pid: 2, started_by: "owner")
    cards.finish!(done, state: "finished", exit_status: 0, result: "ok")
    queued = cards.queue!(kind: "load", scope: "a", queued_by: "crawl run X: +3 held")
    live = cards(now: @now - 120).start!(kind: "crawl", scope: "b", pid: 1, started_by: "owner")

    assert_match(/\A20261120T120000Z-load-a-queued\z/, queued)
    card = cards.find(queued)
    assert_equal ["queued", "queued", nil, nil], [card.state, card.recorded_state, card.pid, card.started_at]
    assert_equal @now, card.queued_at
    assert_equal "crawl run X: +3 held", card.queued_by
    assert card.queued?
    refute card.live?
    assert_equal [live, queued, done], cards.all.map(&:id), "live, then queued, then ended"
    assert_equal [live], cards.live.map(&:id), "a queued card blocks nothing in the overlap table"
  end

  def test_one_queued_card_per_kind_and_scope
    first = cards.queue!(kind: "load", scope: "a", queued_by: "crawl 1")
    assert_equal first, cards(now: @now + 60).queue!(kind: "load", scope: "a", queued_by: "crawl 2")
    refute_equal first, cards.queue!(kind: "load", scope: "b", queued_by: "crawl 3")
    assert_equal "crawl 1", cards.find(first).queued_by
  end

  def test_a_queued_card_is_primed_then_begun_by_its_own_process
    id = cards.queue!(kind: "load", scope: "a", queued_by: "crawl")
    cards.prime!(id, started_by: "owner", log: "/l/a.log", price_seconds: 90, price_note: "ledger")
    assert_equal "queued", cards.find(id).state, "priming does not start it"

    @alive[77] = true
    cards(now: @now + 5).begin!(id, pid: 77)
    card = cards(now: @now + 5).find(id)
    assert_equal ["running", 77, @now + 5, "owner", 90.0, "/l/a.log"],
                 [card.state, card.pid, card.started_at, card.started_by, card.price_seconds, card.log]
    error = assert_raises(Nabu::Ops::RunCards::Error) { cards.begin!(id, pid: 78) }
    assert_match(/is running, not queued/, error.message)
  end

  def test_stopping_reads_stopping_while_the_pid_lives_and_died_when_it_is_gone
    @alive[42] = true
    id = cards.start!(kind: "load", scope: "a", pid: 42, started_by: "owner", price_seconds: 1)
    cards.stopping!(id)
    cards.stopping!(id)
    card = cards(now: @now + 3600).find(id)
    assert_equal "stopping", card.state, "stopping is not computed as overrun"
    assert card.live?
    @alive[42] = false
    assert_equal "died", cards.find(id).state
    cards.finish!(id, state: "stopped", exit_status: 130, result: "stopped")
    assert_raises(Nabu::Ops::RunCards::Error) { cards.stopping!(id) }
  end

  def test_cancel_ends_only_a_queued_card
    id = cards.queue!(kind: "load", scope: "a", queued_by: "crawl")
    cards.cancel!(id, result: "cancelled before it started")
    card = cards.find(id)
    assert_equal ["cancelled", "cancelled before it started", @now], [card.state, card.result, card.finished_at]
    refute card.live?
    refute card.queued?
    assert_raises(Nabu::Ops::RunCards::Error) { cards.cancel!(id, result: "again") }
  end

  def test_close_dead_records_a_died_run_and_refuses_a_live_one
    @alive[42] = true
    id = cards.start!(kind: "crawl", scope: "a", pid: 42, started_by: "owner")
    assert_raises(Nabu::Ops::RunCards::Error) { cards.close_dead!(id, result: "x") }
    @alive[42] = false
    cards.close_dead!(id, result: "died: pid 42 gone")
    card = cards.find(id)
    assert_equal %w[died died], [card.state, card.recorded_state]
    assert_equal "died: pid 42 gone", card.result
    assert_raises(Nabu::Ops::RunCards::Error) { cards.close_dead!(id, result: "again") }
  end

  def test_reconcile_closes_a_died_run_as_finished_at_the_time_its_log_shows
    @alive[42] = true
    id = cards.start!(kind: "load", scope: "a", pid: 42, started_by: "owner")
    done = Time.utc(2026, 11, 20, 11, 30, 0)
    assert_raises(Nabu::Ops::RunCards::Error) { cards.reconcile!(id, finished_at: done, result: "x") }
    @alive[42] = false
    cards.reconcile!(id, finished_at: done, result: "load a done — reconciled from its log")
    card = cards.find(id)
    assert_equal ["finished", "finished", 0, done],
                 [card.state, card.recorded_state, card.exit_status, card.finished_at]
    assert_equal "load a done — reconciled from its log", card.result
    assert_raises(Nabu::Ops::RunCards::Error) { cards.reconcile!(id, finished_at: done, result: "again") }
  end

  # -- the never-fail recorder -------------------------------------------------

  def test_the_recorder_adopts_a_queued_card_and_queues_follow_ups
    store = Nabu::Ops::RunCards.new(dir: @dir, now: -> { @now }, alive: ->(_) { true })
    warnings = []
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: store, warn: ->(line) { warnings << line })
    id = store.queue!(kind: "load", scope: "a", queued_by: "crawl")

    assert_equal id, recorder.adopt!(id, pid: 42)
    recorder.finish!(state: "finished", exit_status: 0, result: "loaded")
    assert_equal "finished", store.find(id).state
    queued = recorder.queue!(kind: "load", scope: "b", queued_by: "crawl run: +1 held")
    assert_equal "queued", store.find(queued).state

    other = Nabu::Ops::RunCards::Recorder.new(cards: store, warn: ->(line) { warnings << line })
    assert_nil other.adopt!(id, pid: 43), "a card that is no longer queued cannot be adopted"
    assert_equal 1, warnings.size
  end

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

  # -- the approval a run started under, the reason a queued card waits -------

  def test_a_card_names_the_approval_it_runs_under
    @alive[42] = true
    id = cards.start!(kind: "embed", scope: "corpus", pid: 42, started_by: "loop", approval: "20261129-embed-corpus")
    assert_equal "20261129-embed-corpus", cards.find(id).approval
    queued = cards.queue!(kind: "load", scope: "a", queued_by: "crawl")
    cards.prime!(queued, started_by: "loop", log: nil, price_seconds: nil, price_note: nil, approval: "x-load-a")
    assert_equal "x-load-a", cards.find(queued).approval
    assert_nil cards.find(cards.queue!(kind: "load", scope: "b", queued_by: "crawl")).approval
    assert_equal "x-load-a", cards.find(queued).to_h["approval"]
  end

  def test_a_queued_card_carries_the_reason_it_waits
    id = cards.queue!(kind: "load", scope: "a", queued_by: "crawl run X: +3 held")
    cards.note!(id, note: "held: a rebuild is running\nsecond line")
    card = cards.find(id)
    assert_equal ["queued", "held: a rebuild is running"], [card.state, card.note]
    assert_equal "held: a rebuild is running", card.to_h["note"]
  end

  # A live run says what it is waiting on (a crawl's recovery wait); the
  # note clears when it no longer holds, and an ended card takes none.
  def test_a_running_card_carries_a_note_until_it_is_cleared_and_an_ended_one_takes_none
    @alive[77] = true
    id = cards.start!(kind: "crawl", scope: "a", pid: 77, started_by: "loop")
    cards.note!(id, note: "recovery wait 1/5: waiting 30m00s")
    assert_equal "recovery wait 1/5: waiting 30m00s", cards.find(id).note
    cards.note!(id, note: nil)
    assert_nil cards.find(id).note

    cards.finish!(id, state: "finished", exit_status: 0, result: "done")
    assert_raises(Nabu::Ops::RunCards::Error) { cards.note!(id, note: "too late") }
  end

  def test_the_recorder_notes_its_own_run
    @alive[77] = true
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(line) { flunk line })
    recorder.note!("ignored: no card yet")
    id = recorder.start!(kind: "crawl", scope: "a", pid: 77, started_by: "loop")
    recorder.note!("retry 1/10: waiting 1m00s")
    assert_equal "retry 1/10: waiting 1m00s", cards.find(id).note
    recorder.note!(nil)
    assert_nil cards.find(id).note
  end

  # -- the read marker (`nabu runs changed --mark`) -----------------------------

  def test_the_read_marker_round_trips_and_is_never_read_as_a_card
    assert_nil cards.read_mark
    cards.write_mark!(states: { "a" => "running", "b" => "queued" })
    mark = cards.read_mark
    assert_equal [@now, { "a" => "running", "b" => "queued" }], [mark.at, mark.states]
    assert_empty cards.all
    assert_empty cards.unreadable, "the marker is not a card file"
  end

  # A copy of local/ taken mid-run: on the destination the card is no
  # process — it arrives stopped, pid stripped, resumable by its line.
  def test_a_carried_running_card_arrives_stopped_without_its_pid
    @alive[42] = true
    id = cards.start!(kind: "crawl", scope: "e-rara", pid: 42, started_by: "owner", heartbeat_every: 120)
    later = cards(now: @now + 600)
    later.beat!(id)

    assert later.carry!(id, result: "carried — resume there: bin/nabu runs start crawl e-rara")
    card = cards(now: @now + 9_999).find(id)
    assert_equal %w[stopped stopped], [card.state, card.recorded_state]
    assert_nil card.pid
    assert_equal @now + 600, card.finished_at, "ended at its last sign of life, not the copy's clock"
    assert_match(%r{resume there: bin/nabu runs start crawl e-rara}, card.result)

    bytes = File.read(card.path)
    refute later.carry!(id, result: "again"), "a card no longer running is left as it is"
    assert_equal bytes, File.read(card.path)
  end
end
