# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "stringio"
require "yaml"
require "nabu/ops/long_runs"

# The answer that acts (architecture §20, "Who starts"): the owner's yes
# starts the job through the kind's own start with the request as its
# approval (Control#start_answered!), waits its turn behind a live writer
# outside the request's clock (LongRuns.begin_child / await_turn), writes
# the outcome and rings the owner's alarm once at the end (StepRun), runs a
# basket in series (Chain) — and a died run leaves the request restartable.
# The detach is the suite's seam: the spawner records, and where a test
# needs the child's first acts it runs them in-process (begin_child).
class LongRunsAnsweredTest < Minitest::Test
  L = Nabu::Ops::LongRuns
  A = Nabu::Ops::RunApprovals
  Entry = Struct.new(:slug, :deferred) do
    def index_deferred? = deferred
  end

  def setup
    @tmp = Dir.mktmpdir("long-runs-answered")
    @config = Nabu::Config.new(canonical_dir: File.join(@tmp, "canonical"), db_dir: File.join(@tmp, "db"),
                               local_dir: File.join(@tmp, "local"),
                               sources_path: File.join(@tmp, "config", "sources.yml"),
                               config_path: File.join(@tmp, "config", "nabu.yml"))
    @registry = { "alpha" => Entry.new("alpha", false), "beta" => Entry.new("beta", true) }
    @alive = { Process.pid => true }
    @spawned = []
    @out = StringIO.new
    @register = File.join(@tmp, "run-requests.md")
    FileUtils.mkdir_p(File.join(@config.local_dir, "config"))
    File.write(Nabu::Config.local_settings_path(@config.local_dir),
               YAML.dump("boards" => { "run_requests" => @register }))
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def alive?(pid) = @alive.fetch(pid, false)
  def cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@config.local_dir), alive: method(:alive?))
  def approvals = A.new(dir: A.dir(@config.local_dir), alive: method(:alive?))

  # The child's first acts, in-process, as the spawned child would take
  # them (no wait: the parent found nothing in the way).
  def begin_as_child(args, pid)
    kind, scope, card_id, approval_id = args.first == "alpha" || @registry.key?(args.first) ? ["load", *args] : args
    item = L::ChainItem.new(kind: kind, scope: scope, card_id: card_id, approval_id: approval_id)
    L.begin_child(@config, item, pid: pid, gateway: approvals, run_cards: cards)
  end

  # +child+: the spawner also takes the child's first acts.
  def control(child: true)
    @pids ||= [776]
    spawner = lambda do |script:, args:, log:|
      pid = @pids[0] += 1
      @spawned << [script, args, log]
      @alive[pid] = true
      begin_as_child(args, pid) if child && !args.include?(L::WAIT_FLAG) && script != L::CHAIN_SCRIPT
      pid
    end
    L::Control.new(config: @config, registry: @registry, cards: cards, out: @out, started_by: "owner",
                   terminal: true, spawner: spawner, alive: method(:alive?), sleeper: ->(_) {}, signal: ->(*) {},
                   ledger: -> {}, backlog: ->(_slug) {}, index_forecast: ->(_slug, _added) {}, approvals: approvals)
  end

  def answered(scope = "alpha", kind: "load", hours: 2, **fields)
    name = RunRequestSeed.answered!(approvals, kind: kind, scope: scope, hours: hours, **fields)
    approvals.find(name)
  end

  # -- the acceptance scenario: yes, and the load is running within the call -----

  def test_an_answered_load_starts_at_once_under_its_card_and_reads_running
    record = answered("alpha", estimate_seconds: 1980.0)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    pid = control.start_answered!(record)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    script, args, log = @spawned.first
    assert_equal L::LOAD_SCRIPT, script
    assert_equal ["alpha", args[1], record.id], args, "the load script, the scope, the run card, the request"
    run = cards.find(args[1])
    assert_equal [record.id, "owner", "running", pid], [run.approval, run.started_by, run.state, run.pid]
    after = approvals.find(record.id)
    assert_equal "running", after.state
    assert_equal [args[1], log], [after.runs.first.card, after.runs.first.log]
    assert_match(/^## Running \(1\)$/, File.read(@register))
    assert_operator elapsed, :<, 1.0
    assert_equal ["alpha: started (pid #{pid}) — sync alpha --parse-only; estimate ~33m, limit 2h",
                  "log: #{log}",
                  "the alarm rings when it ends; the outcome is written on the register (stop: bin/nabu no alpha)"],
                 @out.string.lines(chomp: true)
  end

  # The owner shortcut is not taken: the run is guarded and charged.
  def test_an_answered_command_kind_is_started_with_its_request_too
    record = answered("corpus", kind: "maintain")
    control.start_answered!(record)
    script, args, = @spawned.first
    assert_equal [L::RUN_SCRIPT, ["maintain", "corpus", args[2], record.id]], [script, args]
    assert_equal "running", approvals.find(record.id).state
    assert_match(/\Amaintain-corpus: started \(pid \d+\) — index maintain;/, @out.string)
  end

  def test_an_asked_or_ended_request_does_not_start
    asked = RunRequestSeed.ask!(approvals, kind: "load", scope: "alpha")
    error = assert_raises(L::Refused) { control.start_answered!(asked) }
    assert_equal "alpha is asked — only an answered request starts", error.message
    assert_empty @spawned
  end

  # -- queued behind a live writer: the wait is outside the request's clock ------

  def test_beside_a_live_catalog_writer_the_answer_queues_and_the_child_waits_its_turn
    writer = cards.start!(kind: "load", scope: "beta", pid: Process.pid, started_by: "loop")
    record = answered("alpha")
    pid = control.start_answered!(record)

    _script, args, = @spawned.first
    assert_equal ["alpha", args[1], record.id, L::WAIT_FLAG], args
    queued = cards.find(args[1])
    assert_equal ["queued", "waits behind load beta (pid #{Process.pid})"], [queued.state, queued.note]
    assert_equal "answered", approvals.find(record.id).state, "nothing is charged while it waits"
    assert_equal "alpha: answered yes — queued behind load beta (pid #{Process.pid}); it starts by itself when " \
                 "that ends (its limit is not spent while it waits)", @out.string.lines(chomp: true).first

    # The child, in-process: it asks the table, waits (the request still
    # answered), and begins its Guard only once the writer has ended.
    seen = []
    sleeper = lambda do |seconds|
      seen << [seconds, approvals.find(record.id).state]
      cards.finish!(writer, state: "finished", exit_status: 0, result: "load beta done")
    end
    log = StringIO.new
    item = L::ChainItem.new(kind: "load", scope: "alpha", card_id: args[1], approval_id: record.id)
    card, guard = L.begin_child(@config, item, wait: true, pid: pid, sleeper: sleeper, out: log, gateway: approvals,
                                               run_cards: cards)
    assert_equal [[L::WAIT_POLL, "answered"]], seen
    refute_nil card
    refute_nil guard
    assert_equal(["running", pid], cards.find(args[1]).then { |run| [run.state, run.pid] })
    assert_equal "running", approvals.find(record.id).state
    assert_match(/WAIT load alpha: waits behind load beta .* the limit is not spent while it waits/, log.string)
  end

  # The run cards as one waiting child sees them, its first look at the
  # live runs stale: the other waiter takes its turn right after that look
  # (+between+), before this one acts on it.
  class StaleFirstLook < SimpleDelegator
    def initialize(cards, between)
      super(cards)
      @between = between
    end

    def live
      seen = __getobj__.live
      @between&.call
      @between = nil
      seen
    end
  end

  # Two answers queued behind one catalogue writer: when it ends, only one
  # begins; the other sees it at the turn and waits behind it, in series.
  def test_two_answers_queued_behind_one_writer_begin_in_series
    writer = cards.start!(kind: "load", scope: "other", pid: Process.pid, started_by: "loop")
    first = answered("alpha")
    second = answered("beta")
    control.start_answered!(first)
    control.start_answered!(second)
    first_args = @spawned[0][1]
    second_args = @spawned[1][1]
    assert_equal [L::WAIT_FLAG, L::WAIT_FLAG], [first_args.last, second_args.last]
    cards.finish!(writer, state: "finished", exit_status: 0, result: "done")

    first_item = L::ChainItem.new(kind: "load", scope: "alpha", card_id: first_args[1], approval_id: first.id)
    second_item = L::ChainItem.new(kind: "load", scope: "beta", card_id: second_args[1], approval_id: second.id)
    take_first = lambda do
      L.begin_child(@config, first_item, wait: true, pid: 901, sleeper: ->(_) { flunk "the first never waits" },
                                         out: StringIO.new, gateway: approvals, run_cards: cards)
    end
    @alive[901] = true
    @alive[902] = true
    waited = catch(:waits) do
      L.begin_child(@config, second_item, wait: true, pid: 902, sleeper: ->(_) { throw :waits, true },
                                          out: StringIO.new, gateway: approvals,
                                          run_cards: StaleFirstLook.new(cards, take_first))
      false
    end
    assert waited, "the second sees the first at its turn and waits"
    assert_equal "running", cards.find(first_args[1]).state
    waiting = cards.find(second_args[1])
    assert_equal ["queued", "waits behind load alpha (pid 901)"], [waiting.state, waiting.note]
  end

  def test_a_no_while_it_waits_cancels_the_queued_run_and_nothing_begins
    cards.start!(kind: "index", scope: "corpus", pid: Process.pid, started_by: "loop")
    record = answered("alpha")
    control.start_answered!(record)
    _script, args, = @spawned.first
    sleeper = ->(_) { approvals.answer_no!("alpha", started_by: "owner", terminal: true) }
    item = L::ChainItem.new(kind: "load", scope: "alpha", card_id: args[1], approval_id: record.id)
    card, = L.begin_child(@config, item, wait: true, pid: 4242, sleeper: sleeper, out: StringIO.new,
                                         gateway: approvals, run_cards: cards)
    assert_nil card
    assert_equal "cancelled", cards.find(args[1]).state
    assert_equal(["cancelled", []], approvals.find(record.id).then { |request| [request.outcome, request.runs] })
  end

  # -- the end of the run: outcome, used, result, one ring, the render ------------

  class Alarm
    attr_reader :rings

    def initialize = @rings = 0

    def ring!
      @rings += 1
      "the owner's alarm rang (stand-in)"
    end
  end

  class Recorded
    attr_reader :finished

    def beat! = nil
    def finish!(**fields) = @finished = fields
  end

  def run_under(record, streamer:, alarm:)
    guard = A::Guard.begin!(approvals: approvals, approval_id: record.id, run_id: "r1", pid: 4242,
                            clock: -> { 0.0 }, log: "/logs/r1.log")
    L::StepRun.new(kind: "maintain", scope: "corpus", steps: L.command_steps("maintain", "corpus"),
                   card: Recorded.new, out: @out, streamer: streamer, clock: -> { 0.0 }, guard: guard,
                   interrupt: -> {}, monitor: ->(_run) {}, alarm: alarm,
                   now: -> { Time.utc(2026, 12, 23) })
  end

  def test_the_end_of_an_answered_run_writes_outcome_used_and_result_and_rings_once
    record = answered("corpus", kind: "maintain")
    alarm = Alarm.new
    run = run_under(record, streamer: ->(*_argv, &block) { block.call("maintained 3 slices\n") }, alarm: alarm)
    assert_match(/^## Running \(1\)$/, File.read(@register))
    assert_equal 0, run.run!

    ended = approvals.find(record.id)
    assert_equal "succeeded", ended.outcome
    assert_equal({ "seconds" => 0.0, "of" => 7200.0 }, ended.used)
    assert_equal "maintain corpus done: index maintain — last: maintained 3 slices (0.0s)", ended.result
    assert_equal 1, alarm.rings
    assert_match(/^2026-12-23T00:00:00Z ALARM the owner's alarm rang \(stand-in\)$/, @out.string)
    assert_match(/^## Ended \(1\)/, File.read(@register), "the register is re-rendered at the end")

    record = answered("corpus", kind: "maintain")
    failing = ->(*_argv, &_block) { raise Nabu::Shell::Error.new("boom", status: 2, stderr: "") }
    run_under(record, streamer: failing, alarm: alarm).run!
    assert_equal "failed", approvals.find(record.id).outcome
    assert_equal 2, alarm.rings, "a failure rings too, once"
  end

  # -- a basket in series ---------------------------------------------------------

  def test_a_basket_answered_whole_runs_in_one_chain_child_in_order
    first = answered("alpha", basket: "first-loads-2026-12-23", estimate_seconds: 600.0)
    second = answered("beta", basket: "first-loads-2026-12-23", estimate_seconds: 1200.0)
    pid = control.start_basket!("first-loads-2026-12-23", [first, second])

    assert_equal 1, @spawned.size, "one chain child"
    script, args, log = @spawned.first
    assert_equal L::CHAIN_SCRIPT, script
    assert_equal ["load", "alpha", args[2], first.id, "load", "beta", args[6], second.id], args
    assert_equal([first.id, second.id], [args[2], args[6]].map { |id| cards.find(id).approval })
    assert_match(/\Abasket first-loads-2026-12-23: started \(pid #{pid}\) — 2 item\(s\) in series: alpha, beta; /,
                 @out.string)
    assert_match(/estimate ~30m in all/, @out.string)
    assert_match(/basket-first-loads-2026-12-23-.*\.log\z/, log)
  end

  def test_the_chain_runs_each_item_in_turn_skips_one_answered_no_and_rings_once
    first = answered("alpha", basket: "b-2026-12-23")
    second = answered("beta", basket: "b-2026-12-23")
    third = answered("corpus", kind: "maintain", basket: "b-2026-12-23")
    ids = [first, second, third].map { |record| cards.queue!(kind: record.kind, scope: record.scope, queued_by: "t") }
    items = [first, second, third].zip(ids).map do |record, id|
      L::ChainItem.new(kind: record.kind, scope: record.scope, card_id: id, approval_id: record.id)
    end
    order = []
    alarm = Alarm.new
    log = StringIO.new
    run_item = lambda do |item, card, guard, _chain|
      order << item.scope
      approvals.answer_no!("beta", started_by: "owner", terminal: true) if item.scope == "alpha"
      status = item.scope == "corpus" ? 3 : 0
      guard.finish!(ending: "finished", exit_status: status, result: "#{item.scope} ran")
      card.finish!(state: "finished", exit_status: status, result: "#{item.scope} ran")
      status
    end
    chain = L::Chain.new(items: items, cards: cards, approvals: approvals, alarm: alarm, out: log,
                         begin_item: lambda { |item|
                           L.begin_child(@config, item, pid: 4242, gateway: approvals, run_cards: cards)
                         },
                         run_item: run_item)
    lines = chain.run!

    assert_equal %w[alpha corpus], order, "the item answered no before its turn is skipped; a failure goes on"
    assert_equal "alpha: succeeded (exit 0) — alpha ran", lines[0]
    assert_match(/\Abeta: skipped — request beta ended \(cancelled\) before its turn/, lines[1])
    assert_equal "maintain-corpus: failed (exit 3) — corpus ran", lines[2]
    assert_equal "cancelled", cards.find(ids[1]).state
    assert_equal 1, alarm.rings, "the alarm rings once, at the chain's end"
    assert_match(/CHAIN END: 3 item\(s\)/, log.string)
  end

  # -- a death of the child: the request stays restartable ------------------------

  def test_a_died_run_leaves_the_request_running_and_a_new_start_runs_under_it
    record = answered("alpha")
    first_pid = control.start_answered!(record)
    @alive[first_pid] = false # the child died without its end
    died = approvals.find(record.id)
    assert_equal "running", died.state, "a death does not end the request"

    second_pid = control.start_answered!(died)
    restarted = approvals.find(record.id)
    assert_equal "running", restarted.state
    assert_equal([["died", first_pid], [nil, second_pid]],
                 restarted.runs.map { |entry| [entry.ending, entry.pid] })
    assert_operator restarted.runs.first.spent_seconds, :>=, A::TICK, "the died run is charged"
  end
end
