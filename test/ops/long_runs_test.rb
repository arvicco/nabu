# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "stringio"
require "nabu/ops/long_runs"

# The long-run control surface (Nabu::Ops::LongRuns): one detached runner
# behind `nabu runs start|stop` and the rake trickle aliases. The detach
# itself is a seam (the spawner): a real setsid'd child would outlive a
# failing test and race the parallel suite on pid liveness — the trickle
# tests' rule. The load child's body (LoadRun) runs in-process over a fake
# streamer standing in for the `bin/nabu` subprocesses.
class LongRunsTest < Minitest::Test
  L = Nabu::Ops::LongRuns
  Entry = Struct.new(:slug, :deferred, :adapter) do
    def index_deferred? = deferred
    def build_adapter = adapter
  end

  def setup
    @tmp = Dir.mktmpdir("long-runs")
    @config = Nabu::Config.new(canonical_dir: File.join(@tmp, "canonical"), db_dir: File.join(@tmp, "db"),
                               local_dir: File.join(@tmp, "local"),
                               sources_path: File.join(@tmp, "config", "sources.yml"),
                               config_path: File.join(@tmp, "config", "nabu.yml"))
    @registry = { "alpha" => Entry.new("alpha", true, Object.new), "beta" => Entry.new("beta", false, Object.new) }
    @alive = { Process.pid => true }
    @spawned = []
    @signals = []
    @out = StringIO.new
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@config.local_dir), alive: ->(pid) { @alive[pid] })

  def control(started_by: "owner", ledger: -> {}, spawn_pid: 777, dies_at_birth: false, **seams)
    spawner = lambda do |script:, args:, log:|
      @spawned << [script, args, log]
      @alive[spawn_pid] = true unless dies_at_birth
      spawn_pid
    end
    L::Control.new(config: @config, registry: @registry, cards: cards, out: @out, started_by: started_by,
                   spawner: spawner, alive: ->(pid) { @alive.fetch(pid, false) }, sleeper: ->(_) {},
                   signal: ->(sig, pid) { @signals << [sig, pid] }, ledger: ledger, **seams)
  end

  def ledger_with(rows)
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    rows.each { |stage, seconds| Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "alpha", stage: stage, seconds: seconds) }
    ledger
  end

  # -- the starter rule ------------------------------------------------------

  def test_the_one_starter_predicate
    assert L.may_start?("owner")
    refute L.may_start?("loop")
  end

  def test_a_loop_starter_is_refused_with_one_plain_line
    error = assert_raises(L::Refused) { control(started_by: "loop").start!(kind: "load", scope: "alpha") }
    assert_equal "long runs are started by the owner", error.message
    id = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl")
    error = assert_raises(L::Refused) { control(started_by: "loop").start_card!(cards.find(id)) }
    assert_equal "long runs are started by the owner", error.message
    assert_empty @spawned
  end

  def test_an_unknown_kind_or_source_is_refused
    assert_match(/rebuild is not a kind this runner starts \(crawl, load\)/,
                 assert_raises(L::Refused) { control.start!(kind: "rebuild", scope: "alpha") }.message)
    assert_match(/unknown source: nope/, assert_raises(L::Refused) do
      control.start!(kind: "load", scope: "nope")
    end.message)
  end

  # -- the load kind ---------------------------------------------------------

  def test_a_load_start_primes_its_card_prices_it_from_the_ledger_and_detaches_the_child
    ledger = ledger_with([["load", 240], ["index_slice", 60], ["fts_merge", 30]])
    pid = control(ledger: -> { ledger }).start!(kind: "load", scope: "alpha")

    assert_equal 777, pid
    script, args, log = @spawned.first
    assert_equal L::LOAD_SCRIPT, script
    id = args.last
    assert_equal ["alpha", id], args
    assert_equal cards.log_path(id), log, "the load's log sits beside its card"
    card = cards.find(id)
    assert_equal ["queued", "owner", 330.0, log], [card.state, card.started_by, card.price_seconds, card.log],
                 "the child begins the card; the starter primes it"
    assert_match(/ledger: load ~4m .* \+ index ~1m30s \(2 stage\(s\)\)/, card.price_note)
    text = @out.string
    assert_match(/\Aload alpha started \(pid 777\) — sync --parse-only, then index refresh \(index policy deferred\); /,
                 text)
    assert_match(/; run card #{id}$/, text)
    assert_match(/^price: ~5m30s \(ledger: load/, text)
    assert_match(%r{^stop: bin/nabu runs stop #{id}; watch: bin/nabu runs watch$}, text)
    refute ledger.test_connection.nil?
  end

  def test_an_unpriced_load_says_so_plainly
    control.start!(kind: "load", scope: "beta")
    card = cards.all.first
    assert_nil card.price_seconds
    assert_equal "unpriced — the ledger holds no load timing for beta", card.price_note
    assert_match(/^price: unpriced — the ledger holds no load timing for beta$/, @out.string)
    assert_match(/load beta started \(pid 777\) — sync --parse-only; run card/, @out.string)
  end

  def test_a_fresh_load_start_takes_the_source_s_standing_queued_card
    queued = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl run X: +4 held")
    control.start!(kind: "load", scope: "alpha")
    assert_equal [queued], cards.all.map(&:id)
    assert_equal queued, @spawned.first[1].last
  end

  def test_a_queued_card_starts_by_its_id_and_only_a_queued_one
    id = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl")
    control.start_card!(cards.find(id))
    assert_equal ["alpha", id], @spawned.first[1]

    @alive[777] = true
    cards.begin!(id, pid: 777)
    error = assert_raises(L::Refused) { control.start_card!(cards.find(id)) }
    assert_match(/is running, not queued — only a queued card starts by id/, error.message)
  end

  def test_a_load_is_refused_beside_a_live_rebuild
    cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner")
    error = assert_raises(L::Refused) { control.start!(kind: "load", scope: "alpha") }
    assert_match(/the overlap table refuses: a rebuild is running \(pid #{Process.pid}, run card .*\) — /,
                 error.message)
    assert_match(/— load is a catalog writer, which may not start beside a rebuild\z/, error.message)
    assert_empty @spawned
    assert_empty cards.all.select(&:queued?), "a refusal writes no card"
  end

  def test_a_load_beside_a_live_crawl_of_the_same_source_is_admitted
    cards.start!(kind: "crawl", scope: "alpha", pid: Process.pid, started_by: "owner")
    assert_equal 777, control.start!(kind: "load", scope: "alpha")
  end

  def test_a_load_child_that_dies_at_birth_is_reported_with_its_log_tail
    ctl = control(dies_at_birth: true)
    FileUtils.mkdir_p(cards.dir)
    error = assert_raises(L::Refused) do
      ctl.start!(kind: "load", scope: "alpha").tap { flunk "no start reported" }
    end
    assert_match(/the load runner for alpha \(pid 777\) exited at once/, error.message)
    assert_equal %w[queued], cards.all.map(&:state), "the card stays queued — startable again"
  end

  # -- stop --------------------------------------------------------------------

  def test_stop_cancels_a_queued_card
    id = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl")
    assert_equal :cancelled, control.stop!(cards.find(id))
    assert_equal "cancelled", cards.find(id).state
    assert_match(/cancelled the queued load of alpha/, @out.string)
  end

  def test_stop_closes_a_died_card_and_leaves_an_ended_one_alone
    id = cards.start!(kind: "load", scope: "alpha", pid: 4321, started_by: "owner")
    assert_equal "died", cards.find(id).state
    assert_equal :closed, control.stop!(cards.find(id))
    assert_equal %w[died died], [cards.find(id).state, cards.find(id).recorded_state]
    assert_equal :idle, control.stop!(cards.find(id))
    assert_match(/already ended \(died\)/, @out.string)
  end

  def test_stop_of_a_live_load_reads_stopping_and_interrupts_its_process_group
    @alive[555] = true
    id = cards.start!(kind: "load", scope: "alpha", pid: 555, started_by: "owner")
    assert_equal :requested, control.stop!(cards.find(id), wait: 0)
    assert_equal [["INT", 555]], @signals
    assert_equal "stopping", cards.find(id).state
    assert_match(/stop requested for load alpha \(pid 555\)/, @out.string)

    exits = control(signal: lambda { |_sig, pid|
      @alive[pid] = false
      cards.finish!(id, state: "stopped", exit_status: 130, result: "load alpha stopped on request")
    })
    assert_equal :stopped, exits.stop!(cards.find(id), wait: 1)
    assert_match(/load alpha stopped \(pid 555\): load alpha stopped on request/, @out.string)
  end

  def test_stop_refuses_a_kind_this_runner_did_not_start
    id = cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner")
    error = assert_raises(L::Refused) { control.stop!(cards.find(id)) }
    assert_match(/a rebuild run is not one this runner started/, error.message)
  end

  # -- the crawl kind (the trickle) ---------------------------------------------

  def trickle_paths(slug = "alpha")
    Nabu::Ops::Trickle::Paths.for(local_dir: @config.local_dir, slug: slug)
  end

  def trickle_for(alive)
    lambda do |slug|
      Nabu::Ops::Trickle::Control.new(paths: trickle_paths(slug), canonical_dir: @config.canonical_dir,
                                      alive: alive, spawner: ->(**) { 888 }, out: @out, sleeper: ->(_) {},
                                      cards: cards)
    end
  end

  def test_stop_of_a_live_crawl_reads_stopping_and_raises_the_trickle_s_stop_flag
    paths = trickle_paths
    FileUtils.mkdir_p(paths.dir)
    File.write(paths.pid, "888\n")
    @alive[888] = true
    id = cards.start!(kind: "crawl", scope: "alpha", pid: 888, started_by: "owner")
    ctl = control(trickle: trickle_for(->(pid) { pid == 888 }))

    assert_equal :requested, ctl.stop!(cards.find(id), wait: 0)
    assert File.exist?(paths.stop), "the trickle's own stop flag"
    assert_equal "stopping", cards.find(id).state
    assert_match(/stop requested for alpha \(pid 888\)/, @out.string, "the trickle's own message")
  end

  # A trickle started by the code before run cards: a pidfile and a log,
  # no card. The rake alias and `nabu runs` read and stop it unchanged.
  def test_a_cardless_trickle_is_named_and_stops_through_the_crawl_alias
    paths = trickle_paths("wellcome")
    FileUtils.mkdir_p(paths.dir)
    File.write(paths.pid, "999\n")
    File.write(paths.log, "t1 START wellcome/zips (pid 999): held 1, remaining 5 — delay 30.0s/request, slice 60\n")
    alive = ->(pid) { pid == 999 }

    assert_equal [["wellcome", 999]],
                 L.cardless_trickles(trickle_dir: paths.dir, live: cards.live, alive: alive)
    carded = cards.start!(kind: "crawl", scope: "wellcome", pid: 999, started_by: "owner")
    assert_empty L.cardless_trickles(trickle_dir: paths.dir, live: [cards.find(carded)], alive: alive)

    FileUtils.rm_rf(cards.dir)
    assert_equal :requested, control(trickle: trickle_for(alive)).stop_crawl("wellcome", wait: 0)
    assert File.exist?(paths.stop), "the same stop flag the running old runner checks"
    assert_match(/stop requested for wellcome \(pid 999\)/, @out.string)
  end

  def test_a_crawl_start_runs_the_trickle_start_and_keeps_its_refusals
    engines_adapter = Object.new
    def engines_adapter.paced_crawls(_dir) = {}
    @registry["alpha"] = Entry.new("alpha", true, engines_adapter)
    error = assert_raises(L::Refused) { control(trickle: trickle_for(->(_) { false })).start!(kind: "crawl", scope: "alpha") }
    assert_match(/alpha has no paced_crawls lanes/, error.message)
  end

  # -- the load child's body ---------------------------------------------------

  class Recorded
    attr_reader :beats, :finished

    def initialize = @beats = 0
    def beat! = @beats += 1
    def finish!(**fields) = @finished = fields
  end

  def load_run(deferred: true, streamer: nil, card: Recorded.new)
    calls = []
    streamer ||= lambda do |*argv, &block|
      calls << argv
      block.call("loaded #{argv[1]}\n")
    end
    run = L::LoadRun.new(slug: "alpha", deferred: deferred, card: card, out: @out, streamer: streamer,
                         clock: -> { 0.0 }, now: -> { Time.utc(2026, 11, 29) })
    [run, calls, card]
  end

  def test_the_load_runs_the_parse_only_sync_then_the_deferred_refresh
    run, calls, card = load_run
    assert_equal 0, run.run!
    assert_equal [[L::BIN, "sync", "alpha", "--parse-only", "--accept-long"],
                  [L::BIN, "index", "refresh", "alpha", "--accept-long"]], calls
    assert_equal 2, card.beats
    assert_equal({ state: "finished", exit_status: 0,
                   result: "load alpha done: sync --parse-only + index refresh — last: loaded index (0.0s)" },
                 card.finished)
    assert_match(/^2026-11-29T00:00:00Z STEP sync --parse-only: sync alpha --parse-only --accept-long$/, @out.string)
    assert_match(/^  loaded sync$/, @out.string)
    assert_match(/^2026-11-29T00:00:00Z END load alpha done/, @out.string)
  end

  def test_an_inline_source_s_load_is_the_sync_alone
    run, calls, = load_run(deferred: false)
    run.run!
    assert_equal 1, calls.size
  end

  def test_a_failing_step_ends_the_load_with_its_exit_status_and_last_line
    streamer = lambda do |*argv, &block|
      block.call("index preflight: refusing\n")
      raise Nabu::Shell::Error.new("boom", status: 1, stderr: "") if argv[1] == "sync"
    end
    run, _calls, card = load_run(streamer: streamer)
    assert_equal 1, run.run!
    assert_equal "finished", card.finished[:state]
    assert_match(/\Aload alpha failed at sync --parse-only \(exit 1\): index preflight: refusing/,
                 card.finished[:result])
  end

  def test_a_stop_request_ends_the_load_at_the_step_in_flight_or_the_next_boundary
    run = nil
    streamer = lambda do |*argv, &_block|
      run.request_stop!
      raise Nabu::Shell::Error.new("interrupted", status: 130, stderr: "") if argv[1] == "index"
    end
    run, _calls, card = load_run(streamer: streamer)
    assert_equal 130, run.run!
    assert_equal ["stopped", 130, "load alpha stopped on request before index refresh (0.0s)"],
                 card.finished.values_at(:state, :exit_status, :result)

    interrupted = nil
    streamer = lambda do |*_argv, &_block|
      interrupted.request_stop!
      raise Nabu::Shell::Error.new("interrupted", status: 130, stderr: "")
    end
    interrupted, _calls, card = load_run(streamer: streamer)
    interrupted.run!
    assert_equal "load alpha stopped on request during sync --parse-only (0.0s)", card.finished[:result]
  end

  # -- the load price ------------------------------------------------------------

  def test_the_load_price_reads_the_sync_forecasts_ledger_rows
    ledger = ledger_with([["load", 100], ["index_slice", 20]])
    price = L.load_price(ledger, slug: "alpha")
    assert_equal 120.0, price.seconds
    assert price.priced?
    refute L.load_price(nil, slug: "alpha").priced?
    refute L.load_price(ledger, slug: "beta").priced?, "another source's rows never price this one"
  ensure
    ledger&.disconnect
  end

  # -- the in-process long commands' card ----------------------------------------

  def test_a_command_card_records_this_process_and_ends_once
    card = L::CommandCard.open(kind: "embed", scope: "corpus", local_dir: @config.local_dir, price_seconds: 90,
                               price_note: "census")
    read = cards.find(card.id)
    assert_equal ["embed", "corpus", Process.pid, "running", 90.0, "owner", nil],
                 [read.kind, read.scope, read.pid, read.state, read.price_seconds, read.started_by,
                  read.heartbeat_every]
    card.done!("embedded 3 passages")
    card.close!(RuntimeError.new("late"))
    assert_equal ["finished", 0, "embedded 3 passages"], ending(card.id)
  end

  def ending(id)
    card = cards.find(id)
    [card.state, card.exit_status, card.result]
  end

  def test_a_command_card_closed_by_an_error_or_an_interrupt
    failed = L::CommandCard.open(kind: "index", scope: "a,b", local_dir: @config.local_dir)
    failed.close!(Thor::Error.new("index refresh: boom\nmore"))
    assert_equal ["finished", 1, "index of a,b did NOT complete (index refresh: boom)"], ending(failed.id)

    stopped = L::CommandCard.open(kind: "lemma", scope: "lat", local_dir: @config.local_dir)
    stopped.close!(Interrupt.new)
    assert_equal ["stopped", 130, "lemma of lat interrupted (Interrupt)"], ending(stopped.id)
  end

  def test_the_refusal_line_is_the_table_s
    assert_nil L.refusal(kind: "embed", scope: "corpus", local_dir: @config.local_dir, label: "embed")
    id = cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner")
    assert_equal "embed refused — a rebuild is running (pid #{Process.pid}, run card #{id}) — embed is a " \
                 "side-store writer, which may not start beside a rebuild",
                 L.refusal(kind: "embed", scope: "corpus", local_dir: @config.local_dir, label: "embed")
  end
end
