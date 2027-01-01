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

  # The ask rule's pricer, planted: +prices+ maps [kind, scope] (or
  # :default) to a Price; +calls+ records the asks.
  class StubPricer
    attr_reader :calls

    def initialize(prices)
      @prices = prices
      @calls = []
    end

    def price(kind:, scope:, passages: nil)
      @calls << [kind, scope, passages]
      @prices.fetch([kind, scope]) { @prices.fetch(:default) }
    end

    def rates = Nabu::Ops::RunPricing::RateTable.from(nil, today: Date.new(2026, 12, 23))
  end

  OVER = Nabu::Ops::RunPricing::Price.new(seconds: 3_600.0, note: "first load: measured",
                                          changes: { "documents" => 10, "passages" => 1_000 })
  UNDER = Nabu::Ops::RunPricing::Price.new(seconds: 525.0, note: "re-load: the ledger",
                                           changes: { "documents" => 142 })

  def cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@config.local_dir), alive: ->(pid) { @alive[pid] })

  # +backlog+/+index_forecast+ default to "nothing measured" — the test
  # registry is no paced-crawl roster; the priced tests plant both.
  # +budget+ defaults to no phase allowance, so a priced-over-the-line
  # start asks; the allowance tests pass RunPricing::PHASE_BUDGET.
  def control(started_by: "owner", ledger: -> {}, spawn_pid: 777, dies_at_birth: false, backlog: ->(_slug) {},
              index_forecast: ->(_slug, _added) {}, pricer: StubPricer.new(default: OVER), budget: 0, **seams)
    spawner = lambda do |script:, args:, log:|
      @spawned << [script, args, log]
      @alive[spawn_pid] = true unless dies_at_birth
      spawn_pid
    end
    L::Control.new(config: @config, registry: @registry, cards: cards, out: @out, started_by: started_by,
                   spawner: spawner, alive: ->(pid) { @alive.fetch(pid, false) }, sleeper: ->(_) {},
                   signal: ->(sig, pid) { @signals << [sig, pid] }, ledger: ledger, backlog: backlog,
                   index_forecast: index_forecast, pricer: pricer, budget: budget, **seams)
  end

  def ledger_with(rows)
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    rows.each { |stage, seconds| Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "alpha", stage: stage, seconds: seconds) }
    ledger
  end

  # The index step's forecast for a load (LongRuns::IndexForecast): an
  # append of +rows+ on the sidecar-diff grain, or a whole-slice shadow.
  def append_index(rows, per_document: 10.0)
    write = Nabu::Store::Indexer::FtsWritePath.new(path: :append, written: rows, deleted: 0, forecast: nil)
    L::IndexForecast.new(forecast: Nabu::Store::Indexer::LoadForecast.new(write: write, shadow_rows: nil),
                         added_rows: rows, per_document: per_document, reason: nil)
  end

  def shadow_index(written:, deleted:, shadow_rows:)
    write = Nabu::Store::Indexer::FtsWritePath.new(path: :shadow, written: written, deleted: deleted, forecast: nil)
    L::IndexForecast.new(forecast: Nabu::Store::Indexer::LoadForecast.new(write: write, shadow_rows: shadow_rows),
                         added_rows: written - deleted, per_document: 10.0, reason: nil)
  end

  # A ledger that can price a load of alpha: the parse+load 240 s over 100
  # rows, the append pace 90 s over 300,000 rows, the shadow 3,600 s over
  # 100,000,000 rows.
  def scalable_ledger
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    timings = Nabu::Store::StageTimings
    timings.record!(ledger, kind: "sync", scope: "alpha", stage: "load", seconds: 240, rows: 100)
    timings.record!(ledger, kind: "sync", scope: "other", stage: "fts_append", seconds: 90, rows: 300_000)
    timings.record!(ledger, kind: "sync", scope: "corpus", stage: "fts_shadow", seconds: 3_600, rows: 100_000_000)
    ledger
  end

  # Control seams that scale a load of alpha: nothing unloaded beyond the
  # ledger's last read, and an append of 300,000 rows (= 90 s).
  def scaled_seams = { backlog: ->(_slug) { 0 }, index_forecast: ->(_slug, _added) { append_index(300_000) } }

  # -- the starter rule ------------------------------------------------------

  def test_the_one_starter_predicate
    assert L.may_start?("owner")
    refute L.may_start?("loop")
    assert L.may_start?("loop", approval: Object.new), "the loop, under a written approval"
  end

  NO_APPROVAL = "long runs are started by the owner; the loop starts one over the line only under the owner's yes"

  OVER_WHY = "priced 1h, over the 30m line; the phase budget for longer jobs is 0"
  ASK_WITH = "to ask the owner, repeat the start with --what \"what the job is\" and --follows \"what follows it " \
             "by itself\": it files a run request"

  # Priced over the line without what the request needs, the loop's start
  # is refused and the line says how to ask; nothing is filed.
  def test_a_loop_starter_without_an_approval_is_refused_with_one_plain_line
    error = assert_raises(L::Refused) { control(started_by: "loop").start!(kind: "load", scope: "alpha") }
    assert_equal "#{NO_APPROVAL} — none is answered for load alpha (bin/nabu requests lists them) — " \
                 "#{OVER_WHY}: #{ASK_WITH}", error.message
    refute_kind_of L::Requested, error
    id = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl")
    error = assert_raises(L::Refused) { control(started_by: "loop").start_card!(cards.find(id)) }
    assert_match(/\A#{NO_APPROVAL} — none is answered for load alpha/, error.message)
    assert_empty @spawned
    assert_empty approvals.all, "no request without a reason and a limit"
  end

  # With them, the loop's start over the line files a run request named
  # by its source — every required field: what, follows, why asked (the
  # rule's words), what it changes, the estimate and its basis, the limit
  # (3× the price) and why there, who asked — and starts nothing; a second
  # start names the open one.
  def test_a_loop_start_with_a_reason_files_a_request_and_starts_nothing
    ask = L::Request.new(what: "First load of alpha: 10 texts", follows: "a search probe", queue_row: "Q1",
                         basket: "first-loads")
    loop = control(started_by: "loop", terminal: false)
    error = assert_raises(L::Requested) { loop.start!(kind: "load", scope: "alpha", request: ask) }
    assert_match(/\Anot started — load alpha is over the line; filed run request alpha: estimate ~1h \(first load: /,
                 error.message)
    assert_match(/; limit 3h elapsed — 3× the estimate of 1h; the run is stopped cleanly there; #{OVER_WHY}; /,
                 error.message)
    assert_match(%r{; the owner answers at a terminal: bin/nabu yes alpha \(or bin/nabu no alpha\)\z}, error.message)
    record = approvals.find("alpha")
    assert_equal ["asked", "load", "alpha", 10_800.0, "First load of alpha: 10 texts", "a search probe", "Q1",
                  "loop", false, 3_600.0, OVER_WHY, { "documents" => 10, "passages" => 1_000 }],
                 [record.state, record.kind, record.scope, record.limit_seconds, record.what, record.follows,
                  record.queue_row, record.asked.by, record.asked.terminal, record.estimate_seconds, record.why_asked,
                  record.changes]
    assert_equal "first load: measured", record.basis
    assert_match(/\Afirst-loads-\d{4}-\d\d-\d\d\z/, record.basket)
    assert_equal [1, false], record.priced.values_at("rule_version", "under_line")
    assert_empty Nabu::Ops::RunApprovals.problems(YAML.safe_load_file(record.path)), "a valid format-3 card"

    queued = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl")
    error = assert_raises(L::Requested) { loop.start_card!(cards.find(queued), request: ask) }
    assert_match(/\Anot started — load alpha is already asked as alpha \(asked, asked /, error.message)
    assert_equal 1, approvals.all.size
    assert_empty @spawned

    approvals.answer_yes!("alpha", started_by: "owner", terminal: true)
    loop.start_card!(cards.find(queued))
    assert_equal ["alpha", queued, record.id], @spawned.first[1], "after the yes the loop starts under it"
  end

  # A detached child has no terminal: the crawl's starter is handed to it
  # through the spawn, never read again there.
  def test_the_crawl_start_hands_its_starter_to_the_child
    control, spawned = crawl_start_with(ListLanes.new(%w[a b]))
    control.start!(kind: "crawl", scope: "alpha")
    assert_equal "owner", spawned.last[:started_by]
    FileUtils.rm_f(trickle_paths.pid)
    control.start_crawl(@registry["alpha"], started_by: "loop")
    assert_equal "loop", spawned.last[:started_by], "a restart keeps the card's own starter"
  end

  def test_an_unknown_kind_or_source_is_refused
    assert_match(/rebuild is not a kind this runner starts \(crawl, load, embed, lemma, reuse, maintain, sync, index\)/,
                 assert_raises(L::Refused) { control.start!(kind: "rebuild", scope: "alpha") }.message)
    assert_match(/unknown source: nope/, assert_raises(L::Refused) do
      control.start!(kind: "load", scope: "nope")
    end.message)
  end

  # -- the load kind ---------------------------------------------------------

  def test_a_load_start_primes_its_card_prices_it_from_the_ledger_and_detaches_the_child
    ledger = scalable_ledger
    pid = control(ledger: -> { ledger }, **scaled_seams).start!(kind: "load", scope: "alpha")

    assert_equal 777, pid
    script, args, log = @spawned.first
    assert_equal L::LOAD_SCRIPT, script
    id = args.last
    assert_equal ["alpha", id], args
    assert_equal cards.log_path(id), log, "the load's log sits beside its card"
    card = cards.find(id)
    assert_equal ["queued", "owner", 330.0, log], [card.state, card.started_by, card.price_seconds, card.log],
                 "the child begins the card; the starter primes it"
    assert_match(/ledger: load ~4m .* \+ index ~1m30s \(fts_append scaled: the append of ~300,000 rows/,
                 card.price_note)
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

  def died_load(log_lines, scope: "alpha")
    @alive[4242] = true
    id = cards.start!(kind: "load", scope: scope, pid: 4242, started_by: "owner", log: cards.log_path("died"))
    FileUtils.mkdir_p(File.dirname(cards.log_path("died")))
    File.write(cards.log_path("died"), "#{log_lines.join("\n")}\n")
    @alive[4242] = false
    cards.find(id)
  end

  def test_reconcile_closes_a_died_load_whose_log_shows_its_last_step_done
    now = Time.now.utc
    card = died_load(["#{(now - 120).iso8601} STEP sync --parse-only: sync alpha --parse-only --accept-long",
                      "  parse+load: alpha — 3 documents",
                      "#{(now - 90).iso8601} DONE sync --parse-only",
                      "#{(now - 90).iso8601} STEP index refresh: index refresh alpha --accept-long",
                      "  index refresh: alpha — indexed 3 passages (1s)",
                      "#{(now - 60).iso8601} DONE index refresh"])
    assert_equal :reconciled, control.reconcile!(card)
    closed = cards.find(card.id)
    assert_equal ["finished", 0], [closed.state, closed.exit_status]
    assert_equal (now - 60).to_i, closed.finished_at.to_i
    assert_match(/\Aload alpha done: sync --parse-only \+ index refresh \(1m00s\) — reconciled from its log on \S+Z /,
                 closed.result)
    assert_match(/its last line DONE index refresh at #{Regexp.escape((now - 60).iso8601)}; pid 4242 ended without /,
                 closed.result)
    assert_match(/reconciled #{card.id}: finished, exit 0/, @out.string)
  end

  def test_reconcile_refuses_a_log_that_does_not_end_in_the_last_step_s_done
    now = Time.now.utc.iso8601
    partial = died_load(["#{now} STEP sync --parse-only: sync alpha", "#{now} DONE sync --parse-only",
                         "#{now} STEP index refresh: index refresh alpha"])
    error = assert_raises(L::Refused) { control.reconcile!(partial) }
    assert_match(/its log's last line is "STEP index refresh: index refresh alpha", not DONE index refresh/,
                 error.message)
    assert_match(%r{bin/nabu runs stop #{partial.id}}, error.message, "the died close stays the answer")
    assert_equal "died", cards.find(partial.id).state

    @alive[Process.pid] = true
    live = cards.start!(kind: "load", scope: "alpha", pid: Process.pid, started_by: "owner")
    assert_raises(L::Refused) { control.reconcile!(cards.find(live)) }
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

  # A paced source holding no crawl list (its census never fetched) whose
  # adapter cannot fetch one at crawl start is refused before anything is
  # spawned — never a zero slice called "cone end". An adapter declaring
  # the list hook (ensure_crawl_census!) starts: the runner seeds it.
  class ListLanes
    LANE = Nabu::PacedCrawl::Spec.new(
      name: "pages", ledger_file: ".pages.json", classes: { denied: "denied" }, delay: 1, slice: 5,
      schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
    )

    def initialize(ids) = @ids = ids

    def paced_crawls(dir, progress: nil)
      { "pages" => Nabu::PacedCrawl::Engine.new(spec: LANE, dir: dir, progress: progress, universe: -> { @ids },
                                                held: ->(_) { false }, fetch_one: ->(_) { raise "no network" }) }
    end
  end

  class SeedingListLanes < ListLanes
    def ensure_crawl_census!(*) = raise("the start never fetches — the runner seeds")
  end

  def crawl_start_with(adapter)
    @registry["alpha"] = Entry.new("alpha", true, adapter)
    spawned = []
    trickle = lambda do |slug|
      Nabu::Ops::Trickle::Control.new(paths: trickle_paths(slug), canonical_dir: @config.canonical_dir,
                                      alive: ->(pid) { pid == 888 }, spawner: ->(**args) { (spawned << args) && 888 },
                                      out: @out, sleeper: ->(_) {}, cards: cards)
    end
    [control(trickle: trickle), spawned]
  end

  def test_a_crawl_with_no_list_and_no_way_to_fetch_one_is_refused_and_never_spawned
    control, spawned = crawl_start_with(ListLanes.new([]))
    error = assert_raises(L::Refused) { control.start!(kind: "crawl", scope: "alpha") }
    assert_match(/\Aalpha holds no crawl list \(every lane's census is empty\) and its adapter cannot fetch one /,
                 error.message)
    assert_match(%r{bin/nabu sync alpha}, error.message)
    assert_empty spawned
  end

  def test_a_crawl_with_a_held_list_or_a_list_hook_starts
    [ListLanes.new(%w[a b]), SeedingListLanes.new([])].each do |adapter|
      control, spawned = crawl_start_with(adapter)
      FileUtils.rm_f(trickle_paths.pid)
      control.start!(kind: "crawl", scope: "alpha")
      assert_equal 1, spawned.size, adapter.class.name
    end
  end

  # A never-synced paced source whose list hook writes +count+ ids into
  # the tree (one "request", counted): the universe is what the tree holds.
  class FileListLanes
    LANE = Nabu::PacedCrawl::Spec.new(
      name: "pages", ledger_file: ".pages.json", classes: { denied: "denied" }, delay: 3, slice: 500,
      schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3)
    )

    attr_reader :seeds, :asked

    def initialize(count) = (@count = count) && (@seeds = 0) && (@asked = [])

    def list(dir) = File.join(dir, "list.txt")

    # Every page asked answers 404 (the wider sample's stops), unpaced.
    def paced_crawls(dir, progress: nil)
      universe = -> { File.file?(list(dir)) ? File.readlines(list(dir), chomp: true) : [] }
      fetch_one = lambda do |id|
        @asked << id
        Nabu::PacedCrawl::Outcome.from_body(:denied, http_status: 404, body: "Not Found")
      end
      { "pages" => Nabu::PacedCrawl::Engine.new(spec: LANE, dir: dir, progress: progress, universe: universe,
                                                held: ->(_) { false }, fetch_one: fetch_one, sleeper: ->(_) {}) }
    end

    def ensure_crawl_census!(dir, progress: nil) # rubocop:disable Lint/UnusedMethodArgument
      return nil if File.file?(list(dir))

      @seeds += 1
      FileUtils.mkdir_p(dir)
      File.write(list(dir), (1..@count).map { |n| format("%03d", n) }.join("\n"))
      "list: #{@count} page(s)"
    end
  end

  # The loop's crawl start over the box's own pricer (no ledger: a crawl is
  # priced from its lanes alone).
  def loop_crawl_start_with(adapter, pricer: nil, budget: Nabu::Ops::RunPricing::PHASE_BUDGET)
    @registry["alpha"] = Entry.new("alpha", true, adapter)
    spawned = []
    trickle = lambda do |slug|
      Nabu::Ops::Trickle::Control.new(paths: trickle_paths(slug), canonical_dir: @config.canonical_dir,
                                      alive: ->(pid) { pid == 888 }, spawner: ->(**args) { (spawned << args) && 888 },
                                      out: @out, sleeper: ->(_) {}, cards: cards)
    end
    pricer ||= Nabu::Ops::RunPricing::Pricer.new(config: @config, registry: @registry, ledger: -> {})
    [loop_control(trickle: trickle, pricer: pricer, budget: budget), spawned]
  end

  ASK = L::Request.new(what: "the paced read of alpha", follows: "nothing")
  UNPRICED_CRAWL = Nabu::Ops::RunPricing::Price.new(seconds: nil,
                                                    note: "crawl: no lane's remaining is on record — asked whatever " \
                                                          "its size")
  # An unpriced crawl's request: the limit it asks is the caller's.
  ASK_HOURS = L::Request.new(what: "the paced read of alpha", follows: "nothing",
                             limits: Nabu::Ops::RunApprovals::Limits.new(hours: 3))

  # The incident's read: 135 pages at 3 s, never synced. The loop's start
  # fetches the list itself (one request), prices the read from it
  # (pages × delay, under the half-hour line) and starts — nothing is asked.
  def test_a_loop_crawl_of_a_never_synced_source_fetches_its_list_prices_it_and_starts_under_the_line
    adapter = FileListLanes.new(135)
    control, spawned = loop_crawl_start_with(adapter)
    control.start!(kind: "crawl", scope: "alpha", request: ASK)
    assert_equal 1, adapter.seeds, "the list was fetched once, before the price"
    assert_equal 1, spawned.size, "under the line: the crawl started"
    assert_empty approvals.all, "nothing was asked"
    assert_match(/alpha: crawl list fetched — list: 135 page\(s\)/, @out.string)
  end

  # The owner's ruling of 2027-01-01: inside an adopted phase a paced
  # crawl the loop starts runs without asking, whatever its price, held
  # to 3× its price by a limit its runner enforces (a clean stop, resumed
  # by the next slice) — with no phase allowance at all, since a crawl
  # never draws on it. Its card records the start as the loop's, under no
  # request, with its price.
  def test_a_loop_crawl_priced_over_the_line_starts_unasked_under_its_limit
    adapter = FileListLanes.new(1_000)
    control, spawned = loop_crawl_start_with(adapter, budget: 0)
    control.start!(kind: "crawl", scope: "alpha")
    assert_empty approvals.all, "nothing is asked"
    assert_equal 1, spawned.size
    child = spawned.first
    assert_equal ["limit:9000", "loop", 3_000.0], child.values_at(:approval, :started_by, :price_seconds),
                 "1,000 pages × 3 s = 50m; its limit 3× that, 2h30m"
    assert_match(/pages 1,000 × 3 s declared delay \(the held list\)/, child[:price_note])
    assert_empty adapter.asked, "no request is filed, so no wider sample is taken"
    assert_match(/^price: ~50m \(crawl: pages 1,000 × 3 s declared delay \(the held list\)\)$/, @out.string)
    assert_match(/^not asked — a paced crawl priced 50m is the loop's to start inside an adopted phase, held to 3× /,
                 @out.string)
    assert_match(/; it does not draw on the phase allowance \(.*\); stopped cleanly at its limit, 2h30m$/, @out.string)
  end

  # A paced crawl is fetch-only: a priced crawl the loop started unasked is
  # never counted against the phase allowance the other long jobs share.
  def test_a_loop_crawl_never_counts_against_the_phase_allowance
    id = cards.start!(kind: "crawl", scope: "alpha", pid: 1, started_by: "loop", price_seconds: 7_200.0,
                      price_note: "crawl: the pace")
    assert cards.find(id)
    assert_equal 0, Nabu::Ops::RunPricing.tally(cards: cards.all, since: nil)
    sync = cards.start!(kind: "sync", scope: "beta", pid: 2, started_by: "loop", price_seconds: 2_400.0,
                        price_note: "sync: the pace")
    assert cards.find(sync)
    assert_equal 2_400, Nabu::Ops::RunPricing.tally(cards: cards.all, since: nil)
  end

  # `runs price crawl SLUG` says the same truth the start acts on.
  def test_the_crawl_quote_says_a_loop_start_runs_without_asking
    adapter = FileListLanes.new(1_000)
    control, = loop_crawl_start_with(adapter, budget: 0)
    adapter.ensure_crawl_census!(File.join(@config.canonical_dir, "alpha"))
    quote = control.quote(kind: "crawl", scope: "alpha")
    refute quote[:decision].ask
    assert_equal 9_000, quote[:limit]
    assert_equal "a paced crawl priced 50m is the loop's to start inside an adopted phase, held to 3× its price " \
                 "and resumed by its next slice; it does not draw on the phase allowance (it only fetches; the " \
                 "overlap table admits it beside other work)", quote[:decision].why
  end

  # An UNPRICED crawl still asks (no price, no unasked start) — and the
  # tool fills what the request needs that it can say itself: what the
  # job is (the source's registry name and the price basis) and what
  # follows (its load); the limit, with no price to take 3× of, is still
  # the caller's.
  def test_an_unpriced_crawl_still_asks_and_the_tool_fills_what_and_follows
    adapter = FileListLanes.new(10)
    control, spawned = loop_crawl_start_with(adapter, pricer: StubPricer.new(default: UNPRICED_CRAWL))
    error = assert_raises(L::Refused) { control.start!(kind: "crawl", scope: "alpha") }
    assert_match(/: to ask the owner, repeat the start with --hours N \(no price to take 3x of\): it files a run /,
                 error.message)
    refute_match(/--what|--follows/, error.message, "the tool says both itself for a paced crawl")
    hours = L::Request.new(limits: Nabu::Ops::RunApprovals::Limits.new(hours: 3))
    assert_raises(L::Requested) { control.start!(kind: "crawl", scope: "alpha", request: hours) }
    card = approvals.all.first
    assert_equal "alpha: paced crawl — crawl: no lane's remaining is on record — asked whatever its size",
                 card.what
    assert_equal "load alpha", card.follows
    assert_equal 10_800.0, card.limit_seconds
    assert_empty spawned
  end

  # The name the tool writes is the source's registered name (its
  # adapter's manifest), when it declares one; the caller's words win.
  def test_the_filled_what_names_the_source_by_its_registered_name
    named = Class.new(FileListLanes) do
      def self.manifest = Struct.new(:name).new("Alpha Pages")
    end
    control, = loop_crawl_start_with(named.new(10), pricer: StubPricer.new(default: UNPRICED_CRAWL))
    hours = L::Request.new(follows: "a probe", limits: Nabu::Ops::RunApprovals::Limits.new(hours: 3))
    assert_raises(L::Requested) { control.start!(kind: "crawl", scope: "alpha", request: hours) }
    card = approvals.all.first
    assert_match(/\AAlpha Pages \(alpha\): paced crawl — crawl: no lane's remaining/, card.what)
    assert_equal "a probe", card.follows
  end

  # Before a long read is asked, the wider sample (PacedCrawl::Sample) is
  # taken and what stops is on the card; a crawl the loop starts unasked
  # is never sampled (nothing is asked).
  def test_a_crawl_asked_carries_the_wider_samples_stops_on_its_card
    adapter = FileListLanes.new(1_000)
    control, = loop_crawl_start_with(adapter, pricer: StubPricer.new(default: UNPRICED_CRAWL))
    assert_raises(L::Requested) { control.start!(kind: "crawl", scope: "alpha", request: ASK_HOURS) }
    card = approvals.all.first
    assert_match(/\Aevery 25th of 1000 listed not yet held: 40 asked, 0 served, 0 parsed; 40 stop\(s\): 025 denied/,
                 card.sample)
    assert_equal 40, adapter.asked.size, "at most the sample's cap, at the lane's delay"
    register = Nabu::Ops::RunRequests.new.render(approvals.all, gate: nil, today: Date.new(2026, 12, 25))
    assert_match(/^- \*\*Sample before the read:\*\* every 25th of 1000 listed/, register)
    assert_match(/\Aevery 25th/, Nabu::Ops::RunRequests.to_json_h(card)["sample"])
  end

  def test_the_wider_sample_runs_alone_as_one_call
    adapter = FileListLanes.new(60)
    control, spawned = loop_crawl_start_with(adapter)
    adapter.ensure_crawl_census!(File.join(@config.canonical_dir, "alpha"))
    line = control.sample!("alpha")
    assert_equal "every 20th of 60 listed not yet held: 3 asked, 0 served, 0 parsed; 3 stop(s): 020 denied " \
                 "(HTTP 404); 040 denied (HTTP 404); 060 denied (HTTP 404)", line
    assert_match(/alpha: wider sample before the read — every 20th/, @out.string)
    assert_empty spawned
    assert_empty approvals.all, "a sample files nothing"
  end

  # A standalone sample over a source whose list is not held read
  # nothing: it is refused (rake trickle:sample aborts, non-zero), never
  # returned as if it were a clean sample.
  def test_the_wider_sample_over_a_list_not_held_is_refused
    control, = loop_crawl_start_with(ListLanes.new([]))
    error = assert_raises(L::Refused) { control.sample!("alpha") }
    assert_match(/\Aalpha: the list is not held .*nothing sampled/, error.message)
  end

  def test_a_crawl_under_the_line_is_never_sampled
    adapter = FileListLanes.new(135)
    control, spawned = loop_crawl_start_with(adapter)
    control.start!(kind: "crawl", scope: "alpha", request: ASK)
    assert_equal 1, spawned.size
    assert_empty adapter.asked, "nothing is asked of the owner, so nothing is sampled"
  end

  # A start that could not run is never filed as a request: a source with
  # no list and no way to fetch one is refused before anything is asked.
  def test_a_crawl_that_could_not_start_files_no_request
    control, spawned = loop_crawl_start_with(ListLanes.new([]))
    error = assert_raises(L::Refused) { control.start!(kind: "crawl", scope: "alpha", request: ASK) }
    assert_match(/holds no crawl list/, error.message)
    assert_empty approvals.all, "no card for a run that cannot start"
    assert_empty spawned
  end

  # A source whose adapter declares no paced lanes is no crawl: its read is
  # its sync. Every crawl call — the loop's start with a limit, the owner's
  # start, the price, the wider sample — answers in one sentence naming the
  # kind to use, before anything is built, asked, filed or spawned (it
  # raised NoMethodError from the sample once).
  def test_a_crawl_of_a_source_that_is_no_paced_crawl_names_the_sync_kind
    sentence = "alpha is not a paced crawl (its adapter declares no paced lanes): its read is its sync — " \
               "start it with bin/nabu runs start sync alpha"
    hours = L::Request.new(what: "w", follows: "f", limits: Nabu::Ops::RunApprovals::Limits.new(hours: 2))
    none = Nabu::Ops::RunPricing::Price.new(seconds: nil, note: "crawl: no lane's remaining is on record")
    loop = loop_control(pricer: StubPricer.new(default: none))
    [-> { loop.start!(kind: "crawl", scope: "alpha", request: hours) },
     -> { control.start!(kind: "crawl", scope: "alpha") },
     -> { loop.quote(kind: "crawl", scope: "alpha") },
     -> { loop.sample!("alpha") }].each do |call|
      assert_equal sentence, assert_raises(L::Refused) { call.call }.message
    end
    assert_empty approvals.all
    assert_empty @spawned
  end

  # `runs price` stays read-only: a crawl whose list is not held fetches
  # nothing and says what the start does first; a held list prices it.
  def test_the_crawl_quote_reads_the_held_list_and_never_fetches
    adapter = FileListLanes.new(135)
    control, = loop_crawl_start_with(adapter)
    before = control.quote(kind: "crawl", scope: "alpha")
    assert_nil before[:price].seconds
    assert_match(/its list is not held: a start fetches it first \(one request\) and prices it/,
                 before[:price].note)
    assert_equal 0, adapter.seeds
    adapter.ensure_crawl_census!(File.join(@config.canonical_dir, "alpha"))
    after = control.quote(kind: "crawl", scope: "alpha")
    assert_in_delta 405.0, after[:price].seconds, 0.001, "135 pages × 3 s"
    refute after[:decision].ask
  end

  # A slice recorded over an EMPTY census (run before the list was held)
  # counted no cone: its "0 remaining" is no price — the quote reads the
  # list, or says a start fetches it first.
  def test_a_slice_over_an_empty_census_is_no_remaining_on_record
    adapter = FileListLanes.new(135)
    control, = loop_crawl_start_with(adapter)
    dir = File.join(@config.canonical_dir, "alpha")
    FileUtils.mkdir_p(dir)
    adapter.paced_crawls(dir)["pages"].slice!
    before = control.quote(kind: "crawl", scope: "alpha")
    assert_nil before[:price].seconds, before[:price].note
    assert_match(/its list is not held/, before[:price].note)
    adapter.ensure_crawl_census!(dir)
    after = control.quote(kind: "crawl", scope: "alpha")
    assert_in_delta 405.0, after[:price].seconds, 0.001, "135 pages × 3 s, not the empty slice's 0"
  end

  # The owner's yes to a crawl of a never-synced source starts it at once:
  # the start does not refuse for want of a list the runner fetches.
  def test_a_yes_to_a_crawl_of_a_never_synced_source_starts_it
    adapter = FileListLanes.new(1_000)
    control, spawned = loop_crawl_start_with(adapter)
    name = RunRequestSeed.answered!(approvals, kind: "crawl", scope: "alpha", hours: 3)
    control.start_answered!(approvals.find(name))
    assert_equal 1, spawned.size
    assert_match(/fetches its list of pages first when none is held/, Nabu::Ops::RunApprovals.on_yes("crawl", "alpha"))
  end

  # What a finished plain sync did in full, as a run request names it: its
  # load (unless it only fetched) and its crawl (it fetched, and every lane
  # reached its cone's end — a slice short of it leaves the crawl asked).
  def test_the_kinds_a_sync_did_in_full
    lanes = lambda do |*slices|
      adapter = Object.new
      engines = slices.each_with_index.to_h { |slice, i| ["lane#{i}", Struct.new(:last_slice).new(slice)] }
      adapter.define_singleton_method(:paced_crawls) { |_dir| engines }
      adapter
    end
    done = { "census" => 135, "classification" => "cone_exhausted" }
    short = { "census" => 135, "classification" => "slice_limit", "remaining" => { "after" => 35 } }
    kinds = ->(adapter, **flags) { L.kinds_done_by_sync(adapter: adapter, canonical: @tmp, **flags) }
    assert_equal %w[load crawl], kinds.call(lanes.call(done), parse_only: false, fetch_only: false)
    assert_equal %w[crawl], kinds.call(lanes.call(done), parse_only: false, fetch_only: true)
    assert_equal %w[load], kinds.call(lanes.call(done, short), parse_only: false, fetch_only: false)
    assert_equal %w[load], kinds.call(lanes.call(done), parse_only: true, fetch_only: false), "no fetch, no crawl"
    assert_equal %w[load sync], kinds.call(Object.new, parse_only: false, fetch_only: false),
                 "not a paced source: a fetching sync that loaded did the sync kind's job"
    assert_equal %w[load], kinds.call(Object.new, parse_only: true, fetch_only: false), "no fetch, no sync"
    assert_empty kinds.call(Object.new, parse_only: false, fetch_only: true), "fetched but not loaded: no sync"
  end

  # A plain owner `sync SLUG` closes an answered request of the sync kind
  # as it closes load and crawl requests; the step of a detached run (its
  # run's card id in NABU_RUN_PARENT) closes nothing — its run ends its
  # own card when every step is done.
  def test_a_plain_sync_closes_a_sync_request_and_a_run_step_does_not
    entry = Entry.new("alpha", false, Object.new)
    name = approve(kind: "sync", scope: "alpha", words: "read the source once")
    step = L.close_requests_done_by_sync(config: @config, entry: entry, parse_only: false, fetch_only: false,
                                         done: "bin/nabu sync alpha", env: { L::PARENT_ENV => "card-1" })
    assert_empty step
    assert approvals.find(name).answered?, "a run's own step leaves the card to its run"

    closed = L.close_requests_done_by_sync(config: @config, entry: entry, parse_only: false, fetch_only: false,
                                           done: "bin/nabu sync alpha on 2026-12-28", env: {})
    assert_equal [name], closed.map(&:name)
    assert_equal "succeeded", approvals.find(name).outcome
  end

  # A crawl suspended by declaration is never started — by `runs start`
  # nor by the rake alias (which calls the same start) — and the refusal
  # reads the same declaration, in the same words, as the roster.
  class SuspendedLanes
    LANE = Nabu::PacedCrawl::Spec.new(
      name: "pages", ledger_file: ".pages.json", classes: { denied: "denied" }, delay: 1, slice: 5,
      schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3,
                                               suspended: "await upstream OCR serving")
    )

    def paced_crawls(_dir) = raise("a suspended crawl must be refused before its lanes are built")
  end

  def test_a_suspended_crawl_is_refused_with_its_declared_reason_and_never_spawned
    @registry["alpha"] = Entry.new("alpha", true, SuspendedLanes.new)
    spawned = []
    trickle = lambda do |slug|
      Nabu::Ops::Trickle::Control.new(paths: trickle_paths(slug), canonical_dir: @config.canonical_dir,
                                      alive: ->(_) { false }, spawner: ->(**args) { (spawned << args) && 888 },
                                      out: @out, sleeper: ->(_) {}, cards: cards)
    end
    error = assert_raises(L::Refused) { control(trickle: trickle).start!(kind: "crawl", scope: "alpha") }
    assert_equal "alpha is #{Nabu::PacedCrawl.suspension_note('await upstream OCR serving')}", error.message
    assert_match(/suspended by declaration: await upstream OCR serving — no start applies until the declaration is /,
                 error.message)
    assert_empty spawned
    assert_empty cards.all, "no card is written for a refused start"
  end

  # A crawl parked on the operator's word is refused the same way.
  class ParkedLanes
    LANE = Nabu::PacedCrawl::Spec.new(
      name: "pages", ledger_file: ".pages.json", classes: { denied: "denied" }, delay: 1, slice: 5,
      schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 1, stop_after_zero_slices: 3,
                                               parked: "the operator's word")
    )

    def paced_crawls(_dir) = raise("a parked crawl must be refused before its lanes are built")
  end

  def test_a_parked_crawl_is_refused_with_its_declared_reason_and_never_spawned
    @registry["alpha"] = Entry.new("alpha", true, ParkedLanes.new)
    spawned = []
    trickle = lambda do |slug|
      Nabu::Ops::Trickle::Control.new(paths: trickle_paths(slug), canonical_dir: @config.canonical_dir,
                                      alive: ->(_) { false }, spawner: ->(**args) { (spawned << args) && 888 },
                                      out: @out, sleeper: ->(_) {}, cards: cards)
    end
    error = assert_raises(L::Refused) { control(trickle: trickle).start!(kind: "crawl", scope: "alpha") }
    assert_equal "alpha is #{Nabu::PacedCrawl.parked_note("the operator's word")}", error.message
    assert_empty spawned
  end

  # `rake trickle:start[SLUG]` IS `nabu runs start crawl SLUG`: the same
  # Control#start! — scope check, starter rule, the crawl's checks — so no
  # crawl starts off the carded path. Shown over the real registry with a
  # refusal that spawns nothing: the loop's start is rehearsed before it is
  # priced or asked, so the suspended crawl is refused by its declaration
  # and no request is filed for it (one subprocess; a throwaway canonical/
  # and local/).
  def test_the_rake_start_is_the_runs_start
    require "open3"
    require "yaml"
    project = File.expand_path("../..", __dir__)
    sources = File.join(project, "config", "sources")
    slug = Nabu::SourceRegistry.load(sources).each_source.find do |entry|
      entry.adapter_class.method_defined?(:paced_crawls) && Nabu::PacedCrawl.suspension(entry.adapter_class)
    rescue Nabu::ValidationError
      false
    end&.slug
    refute_nil slug, "the real registry declares a suspended paced crawl"
    config = File.join(@tmp, "nabu.yml")
    File.write(config, YAML.dump("paths" => { "canonical" => @config.canonical_dir, "db" => File.join(@tmp, "db"),
                                              "local" => @config.local_dir, "sources" => sources }))

    _out, err, status = Open3.capture3({ "NABU_CONFIG" => config, "NABU_RUN_BY" => "loop" }, RbConfig.ruby, "-S",
                                       "rake", "-f", File.join(project, "Rakefile"), "trickle:start[#{slug}]",
                                       chdir: project)

    refute status.success?
    assert_match(/trickle:start refused — #{slug} is suspended by declaration: /, err)
    refute_path_exists File.join(@config.local_dir, "trickle"), "nothing was spawned"
    refute_path_exists Nabu::Ops::RunApprovals.dir(@config.local_dir), "nothing was asked"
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

  # -- a dead index step heals itself -------------------------------------------

  # The 2026-12-08 shape: the refresh's writer was killed; the same run
  # re-runs the index refresh once over the pending slice, announced in
  # one HEAL line, and ends done (exit 0).
  def test_a_failed_index_refresh_is_retried_once_as_a_heal_and_the_run_succeeds
    refreshes = 0
    streamer = lambda do |*argv, &block|
      next block.call("loaded sync\n") unless argv[1] == "index"

      refreshes += 1
      if refreshes == 1
        block.call("index watcher: hygiene: engine config restored, WAL truncated, slice alpha left pending — " \
                   "heal: bin/nabu index refresh alpha\n")
        raise Nabu::Shell::Error.new("killed", status: 1, stderr: "")
      end
      block.call("index refresh: alpha — indexed 3 passages\n")
    end
    run, _calls, card = load_run(streamer: streamer)

    assert_equal 0, run.run!
    assert_equal 2, refreshes
    assert_equal ["finished", 0], card.finished.values_at(:state, :exit_status)
    assert_match(/last: index refresh: alpha — indexed 3 passages/, card.finished[:result])
    heal = @out.string.lines.grep(/ HEAL /)
    assert_equal 1, heal.size, "one HEAL line"
    assert_match(/HEAL alpha: index refresh lost its index step \(failed at index refresh \(exit 1\)/, heal.first)
  end

  def test_an_index_refresh_that_fails_again_ends_the_run_naming_the_one_heal_command
    calls = []
    streamer = lambda do |*argv, &block|
      calls << argv
      next block.call("loaded sync\n") unless argv[1] == "index"

      block.call("index refresh: boom\n")
      raise Nabu::Shell::Error.new("boom", status: 1, stderr: "")
    end
    run, _calls, card = load_run(streamer: streamer)

    assert_equal 1, run.run!
    assert_equal 3, calls.size, "sync, refresh, ONE heal — never a third refresh"
    assert_equal "finished", card.finished[:state]
    assert_match(/failed at index refresh \(exit 1\): index refresh: boom — after one heal retry; /,
                 card.finished[:result])
    assert_match(%r{heal with: bin/nabu index refresh alpha \(0\.0s\)\z}, card.finished[:result])
  end

  # An inline source's sync dies in its index step (the watcher's hygiene
  # reports the slice left pending): the run heals with the index
  # refresh. A sync that fails for any other reason is not healed.
  def test_a_sync_whose_index_writer_died_heals_with_one_index_refresh
    calls = []
    streamer = lambda do |*argv, &block|
      calls << argv
      next block.call("index refresh: alpha — indexed 3 passages\n") if argv[1] == "index"

      block.call("index watcher: hygiene: engine config restored, WAL truncated, slice alpha left pending — " \
                 "heal: bin/nabu index refresh alpha\n")
      raise Nabu::Shell::Error.new("killed", status: 137, stderr: "")
    end
    run, _calls, card = load_run(deferred: false, streamer: streamer)

    assert_equal 0, run.run!
    assert_equal [L::BIN, "index", "refresh", "alpha", "--accept-long"], calls.last
    assert_equal ["finished", 0], card.finished.values_at(:state, :exit_status)
    assert_match(/HEAL alpha: sync --parse-only lost its index step/, @out.string)
  end

  def test_a_sync_failing_outside_its_index_step_is_not_healed
    calls = []
    streamer = lambda do |*argv, &block|
      calls << argv
      block.call("parse error\n")
      raise Nabu::Shell::Error.new("boom", status: 1, stderr: "")
    end
    run, = load_run(deferred: false, streamer: streamer)

    assert_equal 1, run.run!
    assert_equal 1, calls.size
    refute_match(/HEAL/, @out.string)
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

  # A stand-in for the `bin/nabu` steps that keeps the REAL streaming path:
  # Shell.stream over a ruby subprocess printing the steps' own kind of
  # line (non-ASCII, as the live refresh's is), exiting +failing+'s status
  # at that step.
  def stand_in_streamer(failing: {})
    lambda do |*argv, &block|
      label = argv[1] == "sync" ? "parse+load" : "index refresh"
      script = "puts %(#{label}: alpha — indexed 3 passages (1s)); exit #{failing.fetch(argv[1], 0)}"
      Nabu::Shell.stream(RbConfig.ruby, "-e", script, &block)
    end
  end

  class Guarded
    attr_reader :ended

    def check = nil
    def passages = nil
    def passages_reason(_processed) = nil
    def finish!(**fields) = @ended = fields
  end

  # The sync's own stop line for a held whole-index pass (SyncRunner::IndexHeld#line).
  HELD_LINE = "  alpha: index step HELD — the write path is the whole-index passages_fts shadow: ~9 rows to " \
              "re-derive. Not started (no terminal attached, no --allow-whole-index): the load is in and the " \
              "slice is left pending (index doctor lists it). Run the index step with: bin/nabu index refresh alpha\n"

  # A load a crawl starts for itself runs its sync without
  # --allow-whole-index, so the sync may hold the index step and exit 0:
  # the run is done, and its result line says the step was held and
  # names the one command that runs it.
  def test_a_load_whose_sync_held_the_index_step_says_so_and_names_the_command
    streamer = lambda do |*_argv, &block|
      block.call("parse+load: alpha\n")
      block.call(HELD_LINE)
      block.call("  analyzed: 2 tables\n")
    end
    run, _calls, card = load_run(deferred: false, streamer: streamer)
    assert_equal 0, run.run!
    assert_equal ["finished", 0], card.finished.values_at(:state, :exit_status)
    assert_match(/\Aload alpha done: sync --parse-only — last: analyzed: 2 tables; index step HELD: the whole-index /,
                 card.finished[:result])
    assert_match(%r{run it with: bin/nabu index refresh alpha \(0\.0s\)\z}, card.finished[:result])
    assert_match(%r{^\S+ END load alpha done: .*index step HELD: .*bin/nabu index refresh alpha}, @out.string)

    plain, = load_run(deferred: false)
    plain.run!
    refute_match(/HELD/, @out.string.lines.last, "a load that held nothing says nothing of it")
  end

  def test_a_load_over_really_streamed_non_ascii_output_ends_with_its_result_line
    run, _calls, card = load_run(streamer: stand_in_streamer)
    assert_equal 0, run.run!
    assert_equal ["finished", 0], card.finished.values_at(:state, :exit_status)
    assert_equal "load alpha done: sync --parse-only + index refresh — last: index refresh: alpha — indexed 3 " \
                 "passages (1s) (0.0s)", card.finished[:result]
    assert_equal Encoding::UTF_8, card.finished[:result].encoding
    assert card.finished[:result].valid_encoding?
  end

  # When an approval's job is finished, per kind (the approval then closes
  # unless standing): a load that ended succeeded with no backlog left; a
  # command kind that ended succeeded. Anything else is not finished.
  def test_the_finished_judgment_per_kind_is_told_to_the_guard_at_the_end
    backlog = [0]
    finished = L.load_finished(-> { backlog.first })
    assert_equal "the load ended succeeded with no backlog", finished.call("finished", 0)
    assert_nil finished.call("finished", 1)
    assert_nil finished.call("stopped", 0)
    backlog[0] = 3
    assert_nil finished.call("finished", 0), "a backlog left: not finished"
    backlog[0] = nil
    assert_nil finished.call("finished", 0), "unmeasured: not finished"
    assert_equal "the embed run ended succeeded — nothing left owed", L.command_finished("embed").call("finished", 0)
    assert_equal "the maintain run ended succeeded", L.command_finished("maintain").call("finished", 0)
    assert_nil L.command_finished("embed").call("stopped", 0), "stopped at its passages allotment: not finished"

    guard = Guarded.new
    run = L::LoadRun.new(slug: "alpha", deferred: false, card: Recorded.new, out: @out, clock: -> { 0.0 },
                         streamer: ->(*_argv, &_block) {}, guard: guard, monitor: ->(_) {},
                         finished: L.load_finished(-> { 0 }))
    assert_equal 0, run.run!
    assert_equal({ ending: "finished", passages: nil, finished: "the load ended succeeded with no backlog",
                   exit_status: 0, result: "load alpha done: sync --parse-only (0.0s)" }, guard.ended)
  end

  def test_an_unexpected_error_in_a_step_still_closes_the_card_and_the_approval_entry
    guard = Guarded.new
    streamer = ->(*_argv, &_block) { raise IOError, "closed stream" }
    run = L::LoadRun.new(slug: "alpha", deferred: true, card: card = Recorded.new, out: @out, streamer: streamer,
                         clock: -> { 0.0 }, now: -> { Time.utc(2026, 11, 29) }, guard: guard, monitor: ->(_) {})
    assert_raises(IOError) { run.run! }
    assert_equal ["finished", 1,
                  "load alpha did NOT complete during sync --parse-only (IOError: closed stream) (0.0s)"],
                 card.finished.values_at(:state, :exit_status, :result)
    assert_equal({ ending: "finished", passages: nil, finished: nil, exit_status: 1,
                   result: "load alpha did NOT complete during sync --parse-only (IOError: closed stream) (0.0s)" },
                 guard.ended, "the run's exit status and result line reach the request: it ends failed")
    assert_match(/^2026-11-29T00:00:00Z END load alpha did NOT complete/, @out.string)

    streamer = ->(*_argv, &_block) { raise Interrupt }
    run, _calls, card = load_run(streamer: streamer)
    assert_raises(Interrupt) { run.run! }
    assert_equal ["stopped", 130, "load alpha interrupted during sync --parse-only (Interrupt) (0.0s)"],
                 card.finished.values_at(:state, :exit_status, :result)
  end

  # -- the load price ------------------------------------------------------------

  def test_the_load_price_scales_both_parts_from_the_ledger
    ledger = scalable_ledger
    price = L.load_price(ledger, slug: "alpha", added: 100, index: append_index(300_000))
    assert_in_delta 480.0 + 90.0, price.seconds, 0.001, "the parse doubled (100 → 200 rows) + the append's 90 s"
    assert price.priced?
    refute price.whole_index
    refute L.load_price(nil, slug: "alpha", added: 100, index: append_index(1)).priced?
    refute L.load_price(ledger, slug: "beta", added: 100, index: append_index(1)).priced?,
           "another source's rows never price this one"
  ensure
    ledger&.disconnect
  end

  # The 2026-12-08 wellcome price: the last run's 4m43s parse plus the
  # last run's 43 s slice, printed "not scaled", fronted a 2h27m load.
  # A part that cannot be scaled leaves the load unpriced — said, with the
  # last run labeled — never a small number offered as the price.
  def test_a_load_that_cannot_be_scaled_is_unpriced_and_says_why
    ledger = scalable_ledger
    unscaled = L.load_price(ledger, slug: "alpha", index: append_index(300_000))
    refute unscaled.priced?
    assert_equal "unpriced — the parse+load cannot be scaled to this load; ledger: load ~4m (last run 4m over 100 " \
                 "rows; not scaled: what was fetched since is not counted here)", unscaled.note

    no_index = L.load_price(ledger, slug: "alpha", added: 100)
    refute no_index.priced?
    assert_match(/\Aunpriced — the index step cannot be scaled \(no index forecast was taken\); ledger: load ~8m/,
                 no_index.note)
    reason = L::IndexForecast.new(forecast: nil, added_rows: nil, per_document: nil, reason: "a stated reason")
    stated = L.load_price(ledger, slug: "alpha", added: 100, index: reason)
    assert_match(/cannot be scaled \(a stated reason\)/, stated.note)
  ensure
    ledger&.disconnect
  end

  # Past the rewrite ceiling the load's index step rebuilds the whole
  # index: the price says so and carries it.
  def test_a_load_past_the_ceiling_prices_the_whole_index_shadow
    ledger = scalable_ledger
    index = shadow_index(written: 5_939_759, deleted: 1_130_632, shadow_rows: 144_419_721)
    price = L.load_price(ledger, slug: "alpha", added: 100, index: index)

    assert price.whole_index
    shadow = 3_600 * 144_419_721 / 100_000_000.0
    remainder = 90 * 5_939_759 / 300_000.0
    assert_in_delta 480 + shadow + remainder, price.seconds, 0.01
    assert_match(/fts_shadow scaled \+ fts_append scaled: the whole-slice shadow — 5,939,759 written, /, price.note)
    assert_match(/1,130,632 deleted, past the 1,000,000-row rewrite ceiling: INCLUDING the whole-index shadow /,
                 price.note)
    assert_match(/shadow rebuild over ~144,419,721 rows/, price.note)
  ensure
    ledger&.disconnect
  end

  # The forecast from the box's stores (read-only): the rows the payloads
  # add, the grain the index step will take.
  def test_the_index_forecast_reads_the_box_stores
    refute L.index_forecast(@config, slug: "alpha", added: nil).scalable?
    assert_equal "what was fetched since is not counted here",
                 L.index_forecast(@config, slug: "alpha", added: nil).reason
    assert_equal "no catalog or fulltext index on this box yet",
                 L.index_forecast(@config, slug: "alpha", added: 5).reason
  end

  def ledger_with_load(seconds:, rows:)
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "alpha", stage: "load", seconds: seconds, rows: rows)
    ledger
  end

  def test_a_crawl_s_load_price_scales_the_last_run_by_the_payloads_the_crawl_added
    ledger = ledger_with_load(seconds: 420, rows: 869)
    price = L.load_price(ledger, slug: "alpha", added: 1982, index: append_index(0))
    assert_in_delta 420 * 2851 / 869.0, price.seconds, 0.001
    assert price.note.start_with?("ledger: load ~22m58s (last run 7m over 869 rows; scaled for 2,851: those + " \
                                  "the 1,982 payload(s) the crawl added) + index"), price.note

    unscaled = L.load_price(ledger, slug: "alpha", index: append_index(0))
    refute unscaled.priced?
    assert_match(/not scaled: what was fetched since is not counted here/, unscaled.note)
  ensure
    ledger&.disconnect
  end

  # With loads on record that count the documents written beside those
  # read, the price follows what this load writes (Ops::LoadCost), not
  # the held count alone.
  def test_a_crawl_s_load_price_follows_the_documents_it_writes_when_the_loads_are_fitted
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    [[100_000, 0, 100.0], [100_000, 20_000, 160.0], [120_000, 40_000, 240.0]].each do |read, written, seconds|
      Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "alpha", stage: "load", seconds: seconds,
                                                rows: read, written: written)
    end
    price = L.load_price(ledger, slug: "alpha", added: 10_000, index: append_index(0))
    assert_in_delta (0.001 * 130_000) + (0.003 * 10_000), price.seconds, 0.001
    assert_match(/load ~2m40s \(130,000 documents read, the 10,000 the crawl added written; fitted over the last 3/,
                 price.note)
  ensure
    ledger&.disconnect
  end

  def test_a_load_price_without_a_recorded_row_count_says_it_is_not_scaled
    ledger = ledger_with_load(seconds: 420, rows: nil)
    price = L.load_price(ledger, slug: "alpha", added: 1982, index: append_index(0))
    refute price.priced?
    assert_equal "unpriced — the parse+load cannot be scaled to this load; ledger: load ~7m (last run 7m; not " \
                 "scaled: the last run recorded no row count)", price.note
    refute L.load_price(ledger, slug: "beta", added: 5).priced?, "no ledger row stays unpriced, scaled or not"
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

  # A step of a detached run (NABU_RUN_PARENT = the run's card) writes no
  # card of its own, and its own admission ask never sees its run.
  def with_parent(id)
    original = ENV.fetch(L::PARENT_ENV, nil)
    ENV[L::PARENT_ENV] = id
    yield
  ensure
    ENV[L::PARENT_ENV] = original
  end

  def test_a_step_of_a_detached_run_writes_no_card_and_is_not_its_own_rival
    parent = cards.start!(kind: "maintain", scope: "corpus", pid: Process.pid, started_by: "loop")
    with_parent(parent) do
      assert_nil L.refusal(kind: "maintain", scope: "corpus", local_dir: @config.local_dir, label: "index maintain")
      card = L::CommandCard.open(kind: "maintain", scope: "corpus", local_dir: @config.local_dir)
      assert_equal parent, card.id
      card.done!("index maintain: done")
      card.close!(RuntimeError.new("x"))
    end
    assert_equal [parent], cards.all.map(&:id), "no second card"
    assert_equal "running", cards.find(parent).state, "the step's end is its run's to record"
    refute_nil L.refusal(kind: "maintain", scope: "corpus", local_dir: @config.local_dir, label: "index maintain"),
               "outside the run, the live maintain refuses a second one"
  end

  # -- run approvals: the loop's starts ------------------------------------------

  def approvals
    Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(@config.local_dir),
                                alive: ->(pid) { @alive.fetch(pid, false) })
  end

  # An answered request (the owner's yes) the loop may start under;
  # returns its name.
  def approve(kind: "load", scope: "alpha", words: "load alpha when it has fetched", hours: 10, **limits)
    RunRequestSeed.answered!(approvals, kind: kind, scope: scope, hours: hours, words: words,
                                        limits: limits.empty? ? nil : Nabu::Ops::RunApprovals::Limits.new(**limits))
  end

  def request_id(name) = approvals.find(name).id

  def loop_control(**seams) = control(started_by: "loop", **seams)

  def test_the_loop_starts_a_run_under_an_answered_request_and_the_card_names_it
    id = request_id(approve(hours: 1))
    loop_control.start!(kind: "load", scope: "alpha")
    script, args, = @spawned.first
    assert_equal L::LOAD_SCRIPT, script
    card = cards.find(args[1])
    assert_equal ["alpha", card.id, id], args, "the child gets the request to hold the run to"
    assert_equal ["loop", id], [card.started_by, card.approval]
    assert_match(/^under request alpha: up to 1h elapsed in all$/, @out.string)
  end

  def test_a_wider_or_other_scope_is_refused
    approve(hours: 1)
    error = assert_raises(L::Refused) { loop_control.start!(kind: "load", scope: "beta") }
    assert_equal "#{NO_APPROVAL} — none is answered for load beta (bin/nabu requests lists them) — #{OVER_WHY}: " \
                 "#{ASK_WITH}", error.message
    @registry["alpha"] = Entry.new("alpha", true, ListLanes.new(%w[a b])) # a crawl's source is a paced one
    unpriced = StubPricer.new(default: UNPRICED_CRAWL) # a priced crawl would start unasked
    error = assert_raises(L::Refused) { loop_control(pricer: unpriced).start!(kind: "crawl", scope: "alpha") }
    assert_match(/none is answered for crawl alpha/, error.message, "another kind needs its own request")
    assert_empty @spawned
  end

  def test_a_run_priced_past_the_hours_left_is_refused
    approve(hours: 0.05)
    ledger = scalable_ledger
    error = assert_raises(L::Refused) do
      loop_control(ledger: -> { ledger }, **scaled_seams).start!(kind: "load", scope: "alpha")
    end
    assert_match(/\Arequest alpha: the run is priced ~5m30s \(ledger: load .*\), /, error.message)
    assert_match(/, more than the 3m its hours limit leaves\z/, error.message)
    assert_empty @spawned
    assert_empty cards.all, "a refusal writes no card"
  end

  def test_a_busy_ended_or_cancelled_request_is_refused
    name = approve(hours: 1)
    approvals.begin_run!(name, run_id: "r1", pid: 4242)
    @alive[4242] = true
    assert_match(/\Arequest alpha already has a live run \(r1, pid 4242\)\z/,
                 assert_raises(L::Refused) { loop_control.start!(kind: "load", scope: "alpha") }.message)
    approvals.end_run!(name, run_id: "r1", ending: "finished", seconds: 600, bytes: nil, passages: nil,
                             exit_status: 0, result: "load alpha done")
    error = assert_raises(L::Refused) { loop_control.start!(kind: "load", scope: "alpha") }
    assert_match(/\A#{NO_APPROVAL} — the last request for load alpha, alpha, ended on \d{4}-\d\d-\d\d: succeeded /,
                 error.message)
    assert_equal "ended", approvals.find(name).state, "a request is one job: its run's end ends it"

    other = approve(hours: 1)
    approvals.answer_no!(other, started_by: "owner", terminal: true)
    assert_match(/\A#{NO_APPROVAL} — the last request for load alpha, alpha-2, ended on .*: cancelled /,
                 assert_raises(L::Refused) { loop_control.start!(kind: "load", scope: "alpha") }.message)
    assert_empty @spawned
  end

  def test_the_loop_starts_a_queued_card_under_a_load_approval
    id = request_id(approve(hours: 2))
    queued = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl run X: +2 held")
    loop_control.start_card!(cards.find(queued))
    assert_equal ["alpha", queued, id], @spawned.first[1]
  end

  def test_the_owner_s_starts_are_unchanged_by_approvals
    approve(hours: 0.01)
    ledger = ledger_with([["load", 240]])
    pricer = StubPricer.new(default: OVER)
    control(ledger: -> { ledger }, pricer: pricer).start!(kind: "load", scope: "alpha")
    assert_equal 2, @spawned.first[1].size, "no approval is handed to the owner's run"
    assert_nil cards.all.first.approval
    assert_empty pricer.calls, "the owner at a terminal is never asked, nor priced by the rule"
  end

  # -- the ask rule (RunPricing) -----------------------------------------------------

  # Priced under the line, the loop's start runs as its own: no request
  # filed, the run card carrying the rule's price, the child handed a
  # transient limit (3× the price, floored and rounded up).
  def test_a_loop_start_priced_under_the_line_starts_unasked_under_a_transient_limit
    loop_control(pricer: StubPricer.new(default: UNDER)).start!(kind: "load", scope: "alpha")
    script, args, = @spawned.first
    assert_equal L::LOAD_SCRIPT, script
    assert_equal ["alpha", args[1], "limit:1800"], args
    card = cards.find(args[1])
    assert_equal ["loop", 525.0, "re-load: the ledger", nil],
                 [card.started_by, card.price_seconds, card.price_note, card.approval]
    assert_match(/^not asked — priced under the line \(~8m45s\); stopped cleanly at its limit, 30m$/, @out.string)
    assert_empty approvals.all, "no request is filed for a run under the line"
  end

  # The phase allowance (the owner's ruling): jobs priced over the line
  # start unasked while they total at most one hour of price since the
  # gate mark; the one that would pass it asks (a job priced over the
  # hour by itself: RunPricingTest).
  def test_the_phase_allowance_lets_longer_jobs_start_unasked_up_to_one_hour_of_price
    forty = Nabu::Ops::RunPricing::Price.new(seconds: 40 * 60, note: "re-load: the ledger", changes: {})
    twenty = Nabu::Ops::RunPricing::Price.new(seconds: 20 * 60, note: "re-load: the ledger", changes: {})
    pricer = StubPricer.new({ %w[load alpha] => forty, %w[load beta] => forty, default: twenty })
    allowance = Nabu::Ops::RunPricing::PHASE_BUDGET
    loop_control(pricer: pricer, budget: allowance).start!(kind: "load", scope: "alpha")
    assert_equal 1, @spawned.size, "40m over the line, inside the hour: started unasked"
    assert_match(/^not asked — priced 40m, over the 30m line, inside the phase allowance \(40m of 1h\); /, @out.string)
    ask = L::Request.new(what: "w", follows: "f")
    assert_raises(L::Requested) do
      loop_control(pricer: pricer, budget: allowance).start!(kind: "load", scope: "beta", request: ask)
    end
    assert_match(/the phase allowance for longer jobs \(1h\) would be passed — 40m already started unasked/,
                 approvals.find("beta").why_asked)
  end

  # A crawl does not draw on the allowance: a loop crawl priced over the
  # line starts unasked whatever the allowance has left, and a load priced
  # over the line beside it still has the whole hour.
  def test_a_crawl_over_the_line_starts_unasked_whatever_the_allowance_has_left
    forty = Nabu::Ops::RunPricing::Price.new(seconds: 40 * 60, note: "crawl: the pace", changes: {})
    control, spawned = loop_crawl_start_with(ListLanes.new(%w[a b]), pricer: StubPricer.new(default: forty), budget: 0)
    control.start!(kind: "crawl", scope: "alpha")
    assert_equal ["limit:7200", 2_400.0], spawned.first.values_at(:approval, :price_seconds)
    assert_empty approvals.all
    cards.start!(kind: "crawl", scope: "alpha", pid: 888, started_by: "loop", price_seconds: 2_400.0,
                 price_note: "crawl: the pace")
    allowance = Nabu::Ops::RunPricing::PHASE_BUDGET
    loop_control(pricer: StubPricer.new(default: forty), budget: allowance).start!(kind: "load", scope: "beta")
    assert_match(/inside the phase allowance \(40m of 1h\)/, @out.string, "the crawl's price counts for nothing")
  end

  def test_a_caller_s_hours_over_three_times_the_price_are_refused
    ask = L::Request.new(what: "w", follows: "f", limits: Nabu::Ops::RunApprovals::Limits.new(hours: 2))
    error = assert_raises(L::Refused) do
      loop_control(pricer: StubPricer.new(default: UNDER)).start!(kind: "load", scope: "alpha", request: ask)
    end
    assert_equal "load alpha: the limit may be at most 3× the price (~8m45s → 30m); --hours 2 is over it",
                 error.message
    assert_empty @spawned
    low = L::Request.new(what: "w", follows: "f", limits: Nabu::Ops::RunApprovals::Limits.new(hours: 0.25))
    loop_control(pricer: StubPricer.new(default: UNDER)).start!(kind: "load", scope: "alpha", request: low)
    assert_equal "limit:900", @spawned.last[1].last, "a lower limit is the caller's to give"
    assert_raises(L::Requested) { loop_control.start!(kind: "load", scope: "beta", request: ask) }
    assert_equal 7_200.0, approvals.find("beta").limit_seconds, "2h is under 3× an hour's price"
  end

  # A job with no price (a command kind with no rate on record) always
  # asks, and its limit is the caller's.
  def test_a_job_with_no_price_always_asks_and_needs_the_caller_s_limit
    none = Nabu::Ops::RunPricing::Price.new(seconds: nil,
                                            note: "no rate of this kind on record — asked whatever its size")
    loop = loop_control(pricer: StubPricer.new(default: none))
    error = assert_raises(L::Refused) do
      loop.start!(kind: "reuse", scope: "alpha", request: L::Request.new(what: "w", follows: "f"))
    end
    assert_match(/— no rate of this kind on record — asked whatever its size: to ask the owner, repeat the start /,
                 error.message)
    assert_match(/with --hours N \(no price to take 3x of\): it files a run request\z/, error.message)
    ask = L::Request.new(what: "w", follows: "f", limits: Nabu::Ops::RunApprovals::Limits.new(hours: 1))
    assert_raises(L::Requested) { loop.start!(kind: "reuse", scope: "alpha", request: ask) }
    card = approvals.find("reuse-alpha")
    assert_equal [nil, 3_600.0], [card.estimate_seconds, card.limit_seconds]
  end

  # THE TREEBANK LOAD: the request filed for it asked two hours on a
  # builder's guess while the ledger said 1m41s for its load stage. Priced
  # by the box's own pricer from the ledger, the loop's start runs without
  # asking, its limit 3× the price — and a guessed 2h is refused.
  def test_the_treebank_load_cannot_be_asked_on_a_builders_guess
    @registry["ud"] = Entry.new("ud", false, Object.new)
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    [["load", 101.21, 107], ["index_slice", 21.2, nil], ["fts_append", 21.2, 1972],
     ["lemma_rollups", 8.44, nil]].each do |stage, seconds, rows|
      Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "ud", stage: stage, seconds: seconds, rows: rows)
    end
    measure = Nabu::Ops::RunPricing::Measure.new(documents: 142, sampled: 142, parse_seconds_sampled: 30.0,
                                                 passages_sampled: 84_588)
    pricer = Nabu::Ops::RunPricing::Pricer.new(config: @config, registry: @registry, ledger: -> { ledger },
                                               sample: ->(_slug) { measure }, backlog: ->(_slug) {})
    guess = L::Request.new(what: "the treebank load", follows: "nothing",
                           limits: Nabu::Ops::RunApprovals::Limits.new(hours: 2))
    error = assert_raises(L::Refused) do
      loop_control(pricer: pricer).start!(kind: "load", scope: "ud", request: guess)
    end
    assert_match(/\Aload ud: the limit may be at most 3× the price \(~2m4\ds → 15m\); --hours 2 is over it\z/,
                 error.message)
    loop_control(pricer: pricer).start!(kind: "load", scope: "ud")
    assert_equal "limit:900", @spawned.last[1].last
    assert_empty approvals.all, "never filed"
  end

  # The detached child's guard: a request's id begins the request's
  # Guard; "limit:SECONDS" a transient one that writes nothing.
  def test_the_child_holds_an_unasked_run_to_a_transient_limit
    guard = L.guard_for(@config, "load", "alpha", "card", "limit:1800")
    assert guard.transient?
    assert_equal 1800.0, guard.allotted.seconds
    assert_nil L.guard_for(@config, "load", "alpha", "card", nil)
    now = 0.0
    transient = Nabu::Ops::RunApprovals::Guard.transient(
      allotted: Nabu::Ops::RunApprovals::Budget.new(seconds: 1800, passages: nil, bytes: nil), clock: -> { now }
    )
    assert_nil transient.check
    now = 1800.0
    assert_equal "limit reached — hours: this run's 30m under the loop's own limit (3x its price) is spent",
                 transient.check
    transient.finish!(ending: "stopped", exit_status: 0, result: "x")
    refute Dir.exist?(Nabu::Ops::RunApprovals.dir(@config.local_dir)), "a transient guard writes nothing"
  end

  # `runs approve` is gone: the owner's own start needs no approval, and
  # the loop's ask is a request the owner answers.
  def test_the_control_surface_writes_no_approval
    refute_respond_to control, :approve!
  end

  # -- the command kinds: embed, lemma, reuse, maintain ----------------------------

  Census = Nabu::Ops::EmbedBacklog::Count

  def census(unembedded: 600)
    count = Census.new(live: 1_000, embedded: 1_000 - unembedded, unembedded: unembedded, basis: "t")
    ->(kind, _scope) { kind == "embed" ? count : nil }
  end

  def embed_ledger
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    Nabu::Store::StageTimings.record!(ledger, kind: "embed", scope: "corpus", stage: "census", seconds: 10, rows: 1_000)
    Nabu::Store::StageTimings.record!(ledger, kind: "embed", scope: "corpus", stage: "encode", seconds: 100,
                                              rows: 1_000)
    ledger
  end

  def test_an_embed_run_prices_itself_from_the_ledger_over_the_cheap_census
    ledger = embed_ledger
    control(ledger: -> { ledger }, measure: census).start!(kind: "embed", scope: "corpus")
    script, args, log = @spawned.first
    assert_equal [L::RUN_SCRIPT, "embed", "corpus"], [script, *args.first(2)]
    card = cards.find(args.last)
    assert_equal ["queued", "owner", 70.0, log], [card.state, card.started_by, card.price_seconds, card.log]
    text = @out.string
    assert_match(/\Aembed corpus started \(pid 777\) — embed; run card #{card.id}$/, text)
    assert_match(/^census: 600 passage\(s\) unembedded at least \(1,000 live, 400 vectors\)$/, text)
    assert_match(/^price: ~1m10s \(ledger: encode .* for 600 owed passage\(s\) \(the cheap census, a lower bound\)/,
                 text)
  end

  def test_an_embed_without_ledger_rows_is_unpriced_and_its_scope_is_the_corpus
    control(measure: census).start!(kind: "embed", scope: "corpus")
    assert_equal "unpriced — the ledger holds no embed encode timing", cards.all.first.price_note
    error = assert_raises(L::Refused) { control.start!(kind: "embed", scope: "core") }
    assert_equal "embed runs over the whole corpus — its scope is corpus, not \"core\"", error.message
  end

  def test_maintain_lemma_and_reuse_price_from_their_ledger_rows_or_say_unpriced
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    Nabu::Store::StageTimings.record!(ledger, kind: "maintain", scope: "corpus", stage: "merge", seconds: 50)
    Nabu::Store::StageTimings.record!(ledger, kind: "reuse", scope: "kanripo", stage: "build", seconds: 900)
    ctl = control(ledger: -> { ledger })
    ctl.start!(kind: "maintain", scope: "corpus")
    @alive.delete(777)
    ctl.start!(kind: "lemma", scope: "la")
    ctl.start!(kind: "reuse", scope: "kanripo")
    by_kind = cards.all.to_h { |card| [card.kind, [card.scope, card.price_seconds, card.price_note]] }
    assert_equal ["corpus", 50.0, "ledger: the last index maintain run"], by_kind["maintain"]
    assert_equal ["lat", nil, "unpriced — the ledger holds no lemma timing for lat"], by_kind["lemma"],
                 "the language resolves to its catalog code"
    assert_equal ["kanripo", 900.0, "ledger: 1 reuse stage(s) of kanripo"], by_kind["reuse"]
    assert_equal([%w[maintain corpus], %w[lemma lat], %w[reuse kanripo]], @spawned.map { |_, args, _| args.first(2) })
  end

  # -- the index kind: one source's index refresh as a run of its own -------

  # `runs start index SLUG` runs `index refresh SLUG --accept-long`,
  # priced from the ledger: the source's last refresh stages (the stages
  # its sync's and refresh's index step record); none = unpriced, said so.
  def test_an_index_run_refreshes_one_source_priced_from_its_last_refresh_stages
    ledger = Nabu::Store::Ledger.open!(File.join(@tmp, "history.sqlite3"))
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "alpha", stage: "index_slice", seconds: 80)
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "alpha", stage: "fts_merge", seconds: 20)
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "alpha", stage: "load", seconds: 999)
    control(ledger: -> { ledger }).start!(kind: "index", scope: "alpha")
    card = cards.all.first
    assert_equal ["index", "alpha", 100.0], [card.kind, card.scope, card.price_seconds]
    assert_equal "ledger: alpha's last index refresh stages (index_slice, fts_merge)", card.price_note
    assert_equal([%w[index alpha]], @spawned.map { |_, args, _| args.first(2) })
    assert_equal [["index refresh", [L::BIN, "index", "refresh", "alpha", "--accept-long"]]],
                 L.command_steps("index", "alpha")
    assert_match(/unknown source: nope/,
                 assert_raises(L::Refused) { control.start!(kind: "index", scope: "nope") }.message)
  end

  def test_an_index_run_without_ledger_rows_is_unpriced
    control.start!(kind: "index", scope: "alpha")
    assert_equal "unpriced — the ledger holds no index refresh timing for alpha", cards.all.first.price_note
  end

  # -- the sync kind: a source's fetching read that is no paced crawl --------

  # A source whose adapter declares its whole read (the indexed-wikisource
  # family's first sync: page by page at the wiki's pace).
  class DeclaredRead
    def self.fetch_declaration = { requests: 985, delay: 3.0 }
  end

  def sync_pricer = Nabu::Ops::RunPricing::Pricer.new(config: @config, registry: @registry, ledger: -> {})

  def test_a_sync_runs_the_fetching_sync_detached_priced_from_the_adapter_s_declared_read
    @registry["alpha"] = Entry.new("alpha", false, DeclaredRead.new)
    control.start!(kind: "sync", scope: "alpha")
    script, args, log = @spawned.first
    assert_equal [L::RUN_SCRIPT, "sync", "alpha"], [script, *args.first(2)]
    card = cards.find(args.last)
    assert_equal ["sync", "alpha", 2_955.0, log], [card.kind, card.scope, card.price_seconds, card.log]
    assert_equal "sync: 985 requests × 3 s declared pace (the adapter's own declaration) — the fetch alone; the " \
                 "answers' own time and the load after it are not in it", card.price_note
    assert_match(/\Async alpha started \(pid 777\) — sync alpha --accept-long; run card #{card.id}$/, @out.string)
    assert_equal [["sync", [L::BIN, "sync", "alpha", "--accept-long"]]], L.command_steps("sync", "alpha")
  end

  # The Catalan Wikisource's first read (about 985 requests at its 3 s
  # pace) is priced from its own declaration — over the half-hour line.
  def test_the_catalan_wikisource_declares_its_read
    require "nabu/adapters/ca_wikisource"
    entry = Entry.new("ca-wikisource", false, Nabu::Adapters::CaWikisource.allocate)
    assert_equal 2_955.0, L.sync_price(entry).seconds
  end

  def test_a_sync_whose_adapter_declares_no_read_is_unpriced_and_says_so
    control.start!(kind: "sync", scope: "beta")
    assert_equal "unpriced — beta's adapter declares no request count and pace for its read",
                 cards.all.first.price_note
    assert_match(/^price: unpriced — beta's adapter declares no request count/, @out.string)
    assert_match(/unknown source: nope/, assert_raises(L::Refused) do
      control.start!(kind: "sync", scope: "nope")
    end.message)
  end

  # The loop's sync goes through the one ask rule, priced by the tool: an
  # hour's declared read (49m15s) over the line asks unless the phase
  # allowance holds it; inside it, it starts under its transient limit;
  # unpriced, it always asks and needs the caller's limit.
  def test_the_loop_s_sync_is_asked_or_started_by_the_ask_rule
    @registry["alpha"] = Entry.new("alpha", false, DeclaredRead.new)
    @registry["gamma"] = Entry.new("gamma", false, DeclaredRead.new)
    ask = L::Request.new(what: "First read of alpha", follows: "a search probe, then the source is wired")
    error = assert_raises(L::Requested) do
      loop_control(pricer: sync_pricer).start!(kind: "sync", scope: "alpha", request: ask)
    end
    assert_match(/\Anot started — sync alpha is over the line; filed run request sync-alpha: estimate ~49m15s /,
                 error.message)
    record = approvals.find("sync-alpha")
    assert_equal ["sync", "alpha", 2_955.0, 9_000.0],
                 [record.kind, record.scope, record.estimate_seconds, record.limit_seconds]
    assert_equal "starts at once: `sync alpha --accept-long`; the log path is printed; the alarm rings when it ends",
                 Nabu::Ops::RunApprovals.on_yes("sync", "alpha")
    assert_empty @spawned

    allowed = loop_control(pricer: sync_pricer, budget: Nabu::Ops::RunPricing::PHASE_BUDGET)
    allowed.start!(kind: "sync", scope: "gamma")
    assert_equal %w[sync gamma], @spawned.last[1].first(2)
    assert_equal "limit:9000", @spawned.last[1].last, "3× the price, rounded up to the quarter hour"
    assert_match(/^not asked — priced 49m15s, over the 30m line, inside the phase allowance/, @out.string)

    error = assert_raises(L::Refused) { loop_control(pricer: sync_pricer).start!(kind: "sync", scope: "beta", request: ask) }
    assert_match(/with --hours N \(no price to take 3x of\): it files a run request\z/, error.message)
    assert_equal 1, @spawned.size
  end

  def test_each_command_kind_asks_the_overlap_table_with_its_own_kind
    cards.start!(kind: "embed", scope: "corpus", pid: Process.pid, started_by: "owner")
    cards.start!(kind: "index", scope: "a", pid: Process.pid, started_by: "owner")
    assert_match(/the overlap table refuses: an embed of corpus is running .* — one run per vectors store\z/,
                 assert_raises(L::Refused) { control(measure: census).start!(kind: "embed", scope: "corpus") }.message)
    assert_match(/— maintain is an index writer, which may not start beside an index writer\z/,
                 assert_raises(L::Refused) { control.start!(kind: "maintain", scope: "corpus") }.message)
    cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner")
    assert_match(/— reuse is a side-store writer, which may not start beside a rebuild\z/,
                 assert_raises(L::Refused) { control.start!(kind: "reuse", scope: "kanripo") }.message)
    assert_empty @spawned
  end

  def test_the_loop_s_embed_under_a_share_measures_the_whole_at_its_first_start
    id = approve(kind: "embed", scope: "corpus", share_percent: 10, share_of: "unembedded")
    ledger = embed_ledger
    loop_control(ledger: -> { ledger }, measure: census).start!(kind: "embed", scope: "corpus")
    approval = approvals.find(id)
    id = approval.id
    assert_equal 600, approval.whole.value
    assert_equal 60, approval.passage_limit
    card = cards.find(@spawned.first[1][2])
    assert_equal 16.0, card.price_seconds, "priced for the 60 passages the share allows, not the 600 owed"
    assert_equal ["embed", "corpus", card.id, id], @spawned.first[1]
  end

  def test_the_command_steps_hand_the_passages_allotment_to_the_command_s_own_limit
    assert_equal [["embed", [L::BIN, "embed", "--limit", "40"]]], L.command_steps("embed", "corpus", passages: 40)
    assert_equal [["lemma-enrich", [L::BIN, "lemma-enrich", "lat"]]], L.command_steps("lemma", "lat")
    assert_equal [["reuse build", [L::BIN, "reuse", "build", "kanripo"]]], L.command_steps("reuse", "kanripo")
    assert_equal [["index maintain", [L::BIN, "index", "maintain"]]], L.command_steps("maintain", "corpus")
  end

  # An explicitly started load is the priced acceptance of its index pass;
  # the loads a crawl starts for itself are not.
  def test_only_an_explicitly_started_load_may_take_the_whole_index_pass
    own = L::LoadRun.steps_for("pap", false)
    refute_includes own.first.last, "--allow-whole-index", "a crawl's own load holds a whole-index pass"
    started = L::LoadRun.steps_for("pap", true, whole_index: true)
    assert_equal [L::BIN, "sync", "pap", "--parse-only", "--accept-long", "--allow-whole-index"], started.first.last
    assert_equal [L::BIN, "index", "refresh", "pap", "--accept-long"], started.last.last
  end

  def test_stop_of_a_live_command_run_interrupts_its_process_group
    @alive[556] = true
    id = cards.start!(kind: "embed", scope: "corpus", pid: 556, started_by: "owner")
    assert_equal :requested, control.stop!(cards.find(id), wait: 0)
    assert_equal [["INT", 556]], @signals
    assert_match(/stop requested for embed corpus \(pid 556\)/, @out.string)
  end

  # -- the runner holds a run to its approval (StepRun + Guard) --------------------

  def guarded(id, run_id:, clock:, size: nil)
    Nabu::Ops::RunApprovals::Guard.begin!(approvals: approvals, approval_id: id, run_id: run_id, pid: 4242,
                                          size: size, clock: -> { clock.first })
  end

  def step_run(kind:, steps:, guard:, streamer:, card: Recorded.new, interrupts: [])
    run = L::StepRun.new(kind: kind, scope: "corpus", steps: steps, card: card, out: @out, streamer: streamer,
                         clock: -> { 0.0 }, now: -> { Time.utc(2026, 11, 29) }, guard: guard,
                         interrupt: -> { interrupts << :int }, monitor: ->(_run) {})
    [run, card]
  end

  # A step the run interrupts: lines until the INT, then the exit a SIGINT'd
  # command takes.
  def interruptible(lines, interrupts, after: nil)
    lambda do |*_argv, &block|
      lines.each_with_index do |text, index|
        after&.call(index)
        block.call(text)
        raise Nabu::Shell::Error.new("interrupted", status: 130, stderr: "") if interrupts.any?
      end
    end
  end

  def test_a_run_stops_itself_at_its_hours_allotment
    id = approve(kind: "embed", scope: "corpus", hours: 1)
    clock = [0.0]
    guard = guarded(id, run_id: "r1", clock: clock)
    interrupts = []
    streamer = interruptible(["encoding\n", "batch 1\n", "batch 2\n"], interrupts,
                             after: ->(index) { clock[0] = 3600.0 if index == 1 })
    run, card = step_run(kind: "embed", steps: L.command_steps("embed", "corpus"), guard: guard,
                         streamer: streamer, interrupts: interrupts)
    assert_equal 0, run.run!
    reason = "limit reached — hours: this run's 1h under request #{id} is spent"
    assert_equal [:int], interrupts, "the run interrupts its own step once"
    assert_equal ["stopped", 0, "embed corpus stopped at its limit during embed — #{reason} (0.0s)"],
                 card.finished.values_at(:state, :exit_status, :result)
    assert_match(/^2026-11-29T00:00:00Z LIMIT #{Regexp.escape(reason)}$/, @out.string)
    entry = approvals.find(id).runs.first
    assert_equal ["stopped", 3600.0, nil], [entry.ending, entry.spent_seconds, entry.passages]
  end

  def test_a_run_stops_itself_at_its_bytes_allotment
    id = approve(kind: "reuse", scope: "corpus", bytes: 1_000, hours: 10)
    clock = [0.0]
    size = [10_000]
    guard = guarded(id, run_id: "r1", clock: clock, size: -> { size.first })
    interrupts = []
    streamer = interruptible(%W[anchors\n universe\n finalize\n], interrupts, after: lambda { |index|
      next unless index == 1

      size[0] = 11_200
      clock[0] = Nabu::Ops::RunApprovals::TICK.to_f
    })
    run, card = step_run(kind: "reuse", steps: [["reuse build", [L::BIN, "reuse", "build", "corpus"]]],
                         guard: guard, streamer: streamer, interrupts: interrupts)
    run.run!
    assert_match(/stopped at its limit during reuse build — limit reached — bytes: \+1200 of this run's 1000/,
                 card.finished[:result])
    assert_equal 1_200, approvals.find(id).runs.first.spent_bytes
  end

  def test_a_run_that_processed_its_passages_allotment_ends_stopped_and_its_request_with_it
    id = approve(kind: "embed", scope: "corpus", passages: 100)
    clock = [0.0]
    guard = guarded(id, run_id: "r1", clock: clock)
    assert_equal 100, guard.passages
    streamer = ->(*_argv, &block) { block.call("embedded 100 passages in 2s (50.0/s); skipped: 0 fresh, 0 empty\n") }
    run, card = step_run(kind: "embed", steps: L.command_steps("embed", "corpus", passages: guard.passages),
                         guard: guard, streamer: streamer)
    run.run!
    assert_equal "stopped", card.finished[:state]
    assert_match(/\Aembed corpus stopped at its limit — limit reached — passages: 100 of this run's 100 /,
                 card.finished[:result])
    assert_match(/ under request #{id}; done: embed — last: embedded 100 passages/, card.finished[:result])
    assert_equal([100, "stopped"], approvals.find(id).then { |request| [request.runs.first.passages, request.outcome] })
    assert_match(/\Aembed-corpus ended on \d{4}-\d\d-\d\d: stopped\z/,
                 assert_raises(Nabu::Ops::RunApprovals::Refused) { guarded(id, run_id: "r2", clock: clock) }.message)

    id = approve(kind: "lemma", scope: "lat", passages: 100)
    guard = guarded(id, run_id: "l1", clock: clock)
    streamer = ->(*_argv, &block) { block.call("lemmatized 30 passages in 2s (15.0/s)\n") }
    run, card = step_run(kind: "lemma", steps: L.command_steps("lemma", "lat", passages: guard.passages),
                         guard: guard, streamer: streamer)
    run.run!
    assert_equal "finished", card.finished[:state], "a run that ran out of work before its allotment finished"
    assert_equal "succeeded", approvals.find(id).outcome, "the job is done: the request ended with its run"
  end

  # -- ruling (3): a finished approved crawl loads what it fetched -----------------

  def follow_up(started_by: "owner", approval_id: nil, runner: nil)
    @loaded = []
    runner ||= lambda do |slug:, deferred:, card:, out:|
      @loaded << [slug, deferred, card.id]
      out.puts("  sync output")
      card.finish!(state: "finished", exit_status: 0, result: "load #{slug} done: sync --parse-only (1.0s)")
      0
    end
    L::CrawlFollowUp.new(cards: cards, slug: "alpha", deferred: true, started_by: started_by,
                         approval_id: approval_id, out: @out, load_runner: runner)
  end

  def queued_load = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl run C: +3 held")

  def test_a_finished_approved_crawl_loads_its_source_when_nothing_else_writes
    cards.start!(kind: "crawl", scope: "beta", pid: Process.pid, started_by: "owner") # fetch-only: never blocks
    id = queued_load
    assert_equal :loaded, follow_up.run!(id)
    assert_equal [["alpha", true, id]], @loaded
    card = cards.find(id)
    assert_equal ["finished", "owner", Process.pid, cards.log_path(id)],
                 [card.state, card.started_by, card.pid, card.log]
    assert_equal "crawl run C: +3 held", card.queued_by, "the card trail: queued by the crawl, run by its process"
    assert_match(/  sync output/, File.read(cards.log_path(id)), "the load's output lands in its own log")
    assert_match(/LOAD alpha \(run card #{id}\) — the finished crawl loads what it fetched/, @out.string)
    assert_match(/LOADED alpha \(run card #{id}\): exit 0 — load alpha done/, @out.string)
  end

  def test_a_crawl_under_an_approval_counts_as_approved
    id = queued_load
    assert_equal :loaded, follow_up(started_by: "loop", approval_id: "20261129-crawl-alpha").run!(id)
  end

  def test_a_busy_box_leaves_the_load_queued_with_the_reason_on_its_card
    sync = cards.start!(kind: "sync", scope: "beta", pid: Process.pid, started_by: "owner")
    id = queued_load
    assert_equal :held, follow_up.run!(id)
    assert_empty @loaded
    card = cards.find(id)
    assert_equal "queued", card.state
    assert_equal "held: a sync of beta is running (pid #{Process.pid}, run card #{sync}) — a finished crawl loads " \
                 "only while nothing else writes; start it with: bin/nabu runs start #{id}", card.note
    assert_match(/HELD load of alpha \(run card #{id}\) — held: a sync of beta/, @out.string)

    cards.finish!(sync, state: "finished", exit_status: 0, result: "ok")
    embed = cards.start!(kind: "embed", scope: "corpus", pid: Process.pid, started_by: "owner")
    assert_equal :held, follow_up.run!(id), "a side-store writer writes too"
    cards.finish!(embed, state: "finished", exit_status: 0, result: "ok")
  end

  def test_a_live_rebuild_leaves_the_load_queued
    cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner")
    id = queued_load
    assert_equal :held, follow_up.run!(id)
    assert_match(/\Aheld: a rebuild is running/, cards.find(id).note)
    assert_empty @loaded
  end

  # The crawl's own load as it runs live: the default load runner (the real
  # LoadRun) over the REAL streamed output, only the command stood in.
  def real_follow_up(**seams)
    L::CrawlFollowUp.new(cards: cards, slug: "alpha", deferred: true, started_by: "owner", approval_id: nil,
                         out: @out, signals: [], **seams)
  end

  def test_a_crawl_s_own_load_closes_its_card_on_success_and_on_a_failing_step
    parent = ENV.fetch(L::PARENT_ENV, nil)
    id = queued_load
    assert_equal :loaded, real_follow_up(streamer: stand_in_streamer).run!(id)
    card = cards.find(id)
    assert_equal ["finished", 0], [card.state, card.exit_status]
    assert_match(/\Aload alpha done: sync --parse-only \+ index refresh — last: index refresh: alpha — indexed 3 /,
                 card.result)
    refute_nil card.finished_at
    assert_match(/DONE index refresh\n.*END load alpha done/, File.read(cards.log_path(id)))
    assert_match(/LOADED alpha \(run card #{id}\): exit 0 — load alpha done/, @out.string)

    failing = queued_load
    real_follow_up(streamer: stand_in_streamer(failing: { "index" => 2 })).run!(failing)
    card = cards.find(failing)
    assert_equal ["finished", 2], [card.state, card.exit_status]
    assert_match(/\Aload alpha failed at index refresh \(exit 2\): index refresh: alpha — indexed 3 passages/,
                 card.result)
  ensure
    ENV[L::PARENT_ENV] = parent
  end

  # The crawl's log carries the held index step and its command on the
  # LOADED line, the line the crawl table reads as the row's last event.
  def test_a_crawl_s_own_load_that_held_the_index_step_says_so_in_the_crawl_log
    parent = ENV.fetch(L::PARENT_ENV, nil)
    id = queued_load
    streamer = ->(*_argv, &block) { block.call(HELD_LINE) }
    follow = L::CrawlFollowUp.new(cards: cards, slug: "alpha", deferred: false, started_by: "owner",
                                  approval_id: nil, out: @out, signals: [], streamer: streamer)
    assert_equal :loaded, follow.run!(id)
    loaded = @out.string.lines.grep(/ LOADED alpha /).first
    assert_match(%r{LOADED alpha \(run card #{id}\): exit 0 — load alpha done: .*index step HELD: .*run it with: \
bin/nabu index refresh alpha}, loaded)
    assert_equal "held", Nabu::Ops::RunRoster::Table.event_word(loaded.sub(/\A\S+ /, ""))
  ensure
    ENV[L::PARENT_ENV] = parent
  end

  def test_a_crawl_s_own_load_is_priced_for_what_the_crawl_added
    ledger = ledger_with_load(seconds: 420, rows: 869)
    id = queued_load
    forecasts = []
    real_follow_up(load_runner: ->(card:, **) { card.finish!(state: "finished", exit_status: 0, result: "ok") && 0 },
                   ledger: -> { ledger }, added: 1982,
                   index_forecast: lambda { |added|
                     forecasts << added
                     append_index(0)
                   }).run!(id)
    card = cards.find(id)
    assert_equal [1982], forecasts, "the index step is forecast for what the crawl added"
    assert_in_delta 420 * 2851 / 869.0, card.price_seconds, 0.001
    assert_match(/scaled for 2,851: those \+ the 1,982 payload\(s\) the crawl added/, card.price_note)
  end

  def test_an_unapproved_crawl_leaves_the_queued_card_exactly_as_before
    id = queued_load
    assert_equal :queued, follow_up(started_by: "loop").run!(id)
    card = cards.find(id)
    assert_equal ["queued", nil], [card.state, card.note]
    assert_equal :none, follow_up.run!(nil), "a crawl that added nothing queued nothing"
  end
end
