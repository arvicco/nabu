# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "stringio"
require "nabu/ops/trickle"

# The trickle runner (Nabu::Ops::Trickle): an owner-fired standing crawl of
# one paced-crawl source, detached from any session, looping the source's
# PacedCrawl slices back to back at the engine's own declared pace until the
# cone ends, the engine's zero-yield budget or a clean stop ends it, a stop
# is requested, or a fatal error. It only crawls (canonical/ through the
# engine); its state is local/trickle/<slug>.{pid,log,stop}.
#
# The loop body (Runner) is tested in-process against a REAL
# PacedCrawl::Engine over fake lambdas (tiny delay, no-op sleeper). The
# daemon wrapper is tested shallowly — Control#start! takes the spawner as
# a seam and the tests hand it a fake: a real setsid'd child would outlive
# a failing test, write into the box's own local/trickle/, and race the
# parallel suite's workers on pid liveness. The spawned entry point
# (Trickle.child_main) is the same Runner the tests drive.
class TrickleTest < Minitest::Test
  P = Nabu::PacedCrawl
  T = Nabu::Ops::Trickle

  def setup
    @tmp = Dir.mktmpdir("trickle-test")
    @paths = T::Paths.new(dir: File.join(@tmp, "local", "trickle"), slug: "alpha")
    @held = {}
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def spec(slice: 2, stop_after: 2, delay: 0.01, periodic_load: P::DEFAULT_PERIODIC_LOAD, answer_seconds: 0.0)
    P::Spec.new(
      name: "books", ledger_file: ".trickle-test.json",
      classes: { denied: "denied", empty: "empty", timeout: "timeout-stuck" },
      delay: delay, slice: slice, answer_seconds: answer_seconds,
      schedule: P::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: stop_after,
                                periodic_load: periodic_load)
    )
  end

  # ids answering :ok land in @held; ids in +refused+ answer :denied; +hook+
  # runs before each answer (the test's way of acting mid-crawl).
  def engine(universe:, refused: [], hook: nil, sleeper: ->(_) {}, **spec_opts)
    P::Engine.new(
      spec: spec(**spec_opts), dir: File.join(@tmp, "canonical", "alpha"),
      universe: -> { universe },
      held: ->(id) { @held.key?(id) },
      fetch_one: lambda do |id|
        hook&.call(id)
        if refused.include?(id)
          P::Outcome.new(status: :denied, evidence: { http_status: 403, body_head: "no" })
        else
          @held[id] = true
          P::Outcome.new(status: :ok, evidence: { http_status: 200, body_head: "" })
        end
      end,
      sleeper: sleeper
    )
  end

  def runner(engines, sleeper: ->(_) {})
    T::Runner.new(slug: "alpha", engines: engines, paths: @paths, pid: 4242, sleeper: sleeper)
  end

  def log_lines = File.readlines(@paths.log, chomp: true)

  # -- the loop body ---------------------------------------------------------

  def test_the_runner_loops_slices_back_to_back_to_the_cone_end
    summary = runner({ "books" => engine(universe: %w[a b c d e f]) }).run!

    assert_equal 6, @held.size, "every id of the cone was crawled"
    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_equal 6, summary.added
    assert_equal 6, summary.held
    assert_equal 0, summary.remaining
    lines = log_lines
    assert_match(%r{\A\S+Z START alpha/books \(pid 4242\): held 0, remaining 6 — delay 0\.01s/request, slice 2\z},
                 lines.first)
    slices = lines.grep(/\A\S+ SLICE /)
    assert_equal 4, slices.size, "three yielding slices + the cone-exhausted one"
    assert_match(%r{SLICE alpha/books #1 \[yield\]: \+2 held, held 2, remaining 4 \(2 asked}, slices.first)
    assert_match(/\[cone-exhausted\]/, slices.last)
    assert_match(/\A\S+Z SUMMARY alpha: 4 slice\(s\), \+6 held, held 6, remaining 0, .+ — cone end/, lines.last)
    refute File.exist?(@paths.pid), "a clean exit removes the pidfile"
  end

  def test_the_pidfile_names_the_runner_while_it_runs
    seen = []
    eng = engine(universe: %w[a b], hook: ->(_id) { seen << File.read(@paths.pid).strip })
    runner({ "books" => eng }).run!
    assert_equal %w[4242 4242], seen
  end

  def test_a_stop_flag_ends_the_runner_cleanly_with_the_summary_line
    eng = engine(universe: %w[a b c d e f], hook: ->(id) { File.write(@paths.stop, "") if id == "c" })
    summary = runner({ "books" => eng }).run!

    assert_equal "stop requested", summary.stop_reason
    assert_equal %w[a b c], @held.keys, "the request in flight finished; no further id was asked"
    assert_equal 3, summary.held
    assert_equal 3, summary.remaining
    assert_match(/STOP alpha: stop requested\z/, log_lines[-2])
    assert_match(/SUMMARY alpha: 2 slice\(s\), \+3 held, held 3, remaining 3, .+ — stop requested\z/, log_lines.last)
    refute File.exist?(@paths.pid)
    refute File.exist?(@paths.stop), "the consumed stop flag is cleared"
    ledger = JSON.parse(File.read(File.join(@tmp, "canonical", "alpha", ".trickle-test.json")))
    refute_includes ledger.values_at("denied", "empty", "timeout-stuck").flatten, "d",
                    "the stop is a clean stop: the next id stays selectable, never ledgered"
  end

  def test_a_signal_style_stop_request_ends_the_runner_the_same_way
    trickle = nil
    eng = engine(universe: %w[a b c d], hook: ->(id) { trickle.request_stop! if id == "a" })
    trickle = runner({ "books" => eng })
    assert_equal "stop requested", trickle.run!.stop_reason
    assert_equal %w[a], @held.keys
  end

  def test_the_engine_zero_yield_budget_stops_the_runner
    summary = runner({ "books" => engine(universe: %w[a b c d e f g h], refused: %w[a b c d e f g h],
                                         stop_after: 2) }).run!

    assert_match(/2 consecutive zero-yield slice\(s\)/, summary.stop_reason)
    assert_equal 2, log_lines.grep(/\A\S+ SLICE /).size
    assert_equal 0, summary.added
    assert_equal 4, summary.remaining
  end

  # A whole-site block hands the slice's refusals back, so the runner stops
  # on the slice that found it instead of re-asking the same pages into
  # the block until the zero-yield budget runs out.
  def test_an_upstream_refusing_slice_stops_the_runner_at_once
    refused = []
    eng = engine(universe: %w[a b c d e f g h], refused: refused, stop_after: 5,
                 hook: ->(id) { refused.replace(%w[a b c d e f g h]) if id == "c" })
    summary = runner({ "books" => eng }).run!

    assert_match(/\Aupstream refusing wholesale — the held-id re-probe of b was refused/, summary.stop_reason)
    assert_equal 2, log_lines.grep(/\A\S+ SLICE /).size
    assert_match(/\[upstream-refusing\]/, log_lines.grep(/\A\S+ SLICE /).last)
    assert_equal 6, summary.remaining, "the block's refusals were handed back: nothing was lost to it"
  end

  # -- the crawl list (a never-synced source) --------------------------------
  # A source whose list (book index, API census) is fetched by its sync
  # holds none before its first sync: the runner's +seed+ (the adapter's
  # ensure_crawl_census! hook) fetches it before the first slice, and a
  # run over an empty census ends saying so — never "cone end".

  def test_the_seed_fetches_the_list_before_the_first_slice
    universe = []
    seeded = []
    seed = lambda do
      seeded << log_lines.size
      universe.push("a", "b", "c")
      "index: 3 pages"
    end
    summary = T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: universe) }, paths: @paths,
                            pid: 4242, sleeper: ->(_) {}, seed: seed).run!

    assert_equal [0], seeded, "seeded once, before anything else was logged"
    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_equal %w[a b c], @held.keys
    assert_match(/\A\S+Z SEED alpha: index: 3 pages\z/, log_lines.first)
    assert_match(%r{START alpha/books .*held 0, remaining 3}, log_lines[1])
  end

  def test_a_seed_that_fetches_nothing_leaves_a_held_list_alone
    summary = T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: %w[a]) }, paths: @paths,
                            pid: 4242, sleeper: ->(_) {}, seed: -> {}).run!

    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_empty log_lines.grep(/ SEED /), "nothing fetched, nothing to say"
  end

  def test_a_failed_seed_stops_the_run_with_its_reason_and_no_slice
    seed = -> { raise Nabu::FetchError, "alpha: the index lists no chapter page" }
    summary = T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: []) }, paths: @paths,
                            pid: 4242, sleeper: ->(_) {}, seed: seed).run!

    assert_match(/\Ano crawl list: fetching it failed — alpha: the index lists no chapter page/, summary.stop_reason)
    refute_match(/cone end/, summary.stop_reason)
    assert_empty log_lines.grep(/ (START|SLICE) /)
    refute File.exist?(File.join(@tmp, "canonical", "alpha", ".trickle-test.json")),
           "no zero slice is ledgered as the cone's end"
  end

  def test_an_empty_census_stops_the_run_never_as_a_cone_end
    [nil, -> {}].each do |seed|
      FileUtils.rm_f(@paths.log)
      summary = T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: []) }, paths: @paths,
                              pid: 4242, sleeper: ->(_) {}, seed: seed).run!

      assert_match(/\Ano crawl list held — every lane's census is empty/, summary.stop_reason)
      refute_match(/cone end/, summary.stop_reason)
      assert_empty log_lines.grep(/ (START|SLICE) /)
    end
    refute File.exist?(File.join(@tmp, "canonical", "alpha", ".trickle-test.json"))
  end

  def test_a_fatal_error_stops_the_runner_with_the_summary_and_no_pidfile
    eng = engine(universe: %w[a b c], hook: ->(id) { raise Nabu::FetchError, "HTTP 400 for #{id}" if id == "b" })
    summary = runner({ "books" => eng }).run!

    assert_match(/\Afatal: Nabu::FetchError: HTTP 400 for b/, summary.stop_reason)
    assert_match(/SUMMARY alpha: .* — fatal: Nabu::FetchError/, log_lines.last)
    assert_empty log_lines.grep(/ RETRY /), "a non-transient error is fatal at once"
    refute File.exist?(@paths.pid)
  end

  # The detached child's crawl → load sequence (Trickle.crawl_then_load):
  # +hold+ stands for the fetch lock (released before the load).
  HOLD = ->(&block) { block.call }

  def test_the_load_follows_the_crawl_once
    followed = []
    run = runner({ "books" => engine(universe: %w[a b]) })
    summary = T.crawl_then_load(run, hold: HOLD, follow_up: ->(ended) { followed << ended })

    assert_equal [summary], followed
  end

  # An exception that is not a Nabu::Error ends the run (its SUMMARY is
  # written on the way out) but used to skip the load of what it fetched:
  # the load still follows, then the exception propagates to the log.
  def test_an_unexpected_exception_still_loads_what_the_crawl_fetched
    followed = []
    eng = engine(universe: %w[a b c], hook: ->(id) { raise TypeError, "bad answer for #{id}" if id == "b" })
    run = runner({ "books" => eng })

    error = assert_raises(TypeError) { T.crawl_then_load(run, hold: HOLD, follow_up: ->(ended) { followed << ended }) }
    assert_equal "bad answer for b", error.message
    assert_equal 1, followed.size
    assert_match(/\Afatal \(unexpected\): TypeError: bad answer for b/, followed.first.stop_reason)
    assert_equal 1, followed.first.added
    assert_match(/SUMMARY alpha: .* fatal \(unexpected\): TypeError/, log_lines.last)
  end

  # Refused before the run began (the lock held elsewhere): nothing ran,
  # nothing is loaded.
  def test_a_run_that_never_began_loads_nothing
    followed = []
    run = runner({ "books" => engine(universe: %w[a]) })
    held = ->(&_block) { raise Nabu::FetchLock::AlreadyHeld.new("alpha", 1) }

    assert_raises(Nabu::FetchLock::AlreadyHeld) do
      T.crawl_then_load(run, hold: held, follow_up: ->(ended) { followed << ended })
    end
    assert_empty followed
  end

  # -- transient upstream failures (the retry rider) ------------------------

  # A hook raising +message+ at +id+ the first +times+ times it is asked.
  def flaky(id, times, message = "transport error for https://up.example/#{id}: Connection reset by peer")
    left = { id => times }
    lambda do |asked|
      next unless left.fetch(asked, 0).positive?

      left[asked] -= 1
      raise Nabu::FetchError, message
    end
  end

  def test_a_transient_failure_backs_off_and_resumes_the_same_lane
    slept = []
    summary = runner({ "books" => engine(universe: %w[a b c d], hook: flaky("b", 2)) },
                     sleeper: ->(seconds) { slept << seconds }).run!

    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_equal %w[a b c d], @held.keys.sort, "the lane resumed and finished the cone"
    retries = log_lines.grep(/ RETRY /)
    assert_equal 2, retries.size
    assert_includes retries[0], "RETRY alpha/books: transient failure 1/10 (transport error for " \
                                "https://up.example/b: Connection reset by peer) — waiting 1m00s"
    assert_match(%r{transient failure 2/10 .* waiting 2m00s, then resuming the lane}, retries[1])
    assert_in_delta 180.0, slept.sum - 0.01, 1e-6, "60 s then 120 s of backoff (plus the lane-opening pace)"
  end

  # One item upstream cannot serve (a persistent 5xx on it) is the engine's
  # unserved rule, never a transient failure of the run: asked once more,
  # recorded, and the run goes on to the end of the cone without a wait.
  def test_one_item_upstream_cannot_serve_neither_waits_nor_stops_the_run
    hook = flaky("b", 99, "HTTP 500 for https://up.example/b")
    summary = runner({ "books" => engine(universe: %w[a b c d], hook: hook) }).run!
    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_equal %w[a c d], @held.keys.sort
    assert_empty log_lines.grep(/ RETRY /)
    assert(log_lines.any? { |line| line.include?("NOT SERVED upstream: b HTTP 500") }, log_lines.join("\n"))
  end

  def test_the_backoff_resets_after_a_request_that_answers
    hook_b = flaky("b", 2)
    hook_d = flaky("d", 1)
    runner({ "books" => engine(universe: %w[a b c d e f], hook: ->(id) { hook_b.call(id) || hook_d.call(id) }) }).run!
    waits = log_lines.grep(/ RETRY /).map { |text| text[/waiting (\S+),/, 1] }
    assert_equal %w[1m00s 2m00s 1m00s], waits, "b's answer reset the streak before d failed"
  end

  def test_ten_consecutive_transient_failures_are_fatal_and_the_wait_caps_at_fifteen_minutes
    slept = []
    summary = runner({ "books" => engine(universe: %w[a b c], hook: flaky("b", 99)) },
                     sleeper: ->(seconds) { slept << seconds }).run!

    assert_match(/\Afatal: Nabu::FetchError: transport error for .*b: Connection reset by peer \(10 consecutive/,
                 summary.stop_reason)
    assert_includes summary.stop_reason, "(10 consecutive transient failures — giving up)"
    waits = log_lines.grep(/ RETRY /).map { |text| text[/waiting (\S+),/, 1] }
    assert_equal %w[1m00s 2m00s 4m00s 8m00s 15m00s 15m00s 15m00s 15m00s 15m00s], waits
    assert_match(/SUMMARY alpha: .* — fatal: Nabu::FetchError/, log_lines.last)
    refute File.exist?(@paths.pid)
  end

  def test_a_rate_limit_stays_fatal_at_once
    summary = runner({ "books" => engine(universe: %w[a b], hook: flaky("b", 1, "HTTP 429 for https://up.example/b")) })
              .run!
    assert_match(/\Afatal: Nabu::FetchError: HTTP 429/, summary.stop_reason)
    assert_empty log_lines.grep(/ RETRY /)
  end

  def test_a_stop_request_interrupts_a_backoff_wait_at_once
    slept = []
    sleeper = lambda do |seconds|
      slept << seconds
      File.write(@paths.stop, "") if slept.size == 4 # inside the 60 s backoff
    end
    summary = runner({ "books" => engine(universe: %w[a b c], hook: flaky("b", 5)) }, sleeper: sleeper).run!

    assert_equal "stop requested", summary.stop_reason
    assert_equal 4, slept.size, "the wait ended at the first step after the stop flag"
    assert_equal 1, log_lines.grep(/ RETRY /).size
  end

  def test_the_transient_classifier
    transient = ["HTTP 503 for https://x/1", "HTTP 502 for https://x/1",
                 "transport error for https://x/1: Connection reset by peer",
                 "transport error for https://x/1: execution expired",
                 "transport error for https://x/1: Failed to open TCP connection to x:443 (Connection refused)",
                 "transport error for https://x/1: end of file reached",
                 "transport error for https://x/1: SSL_read: unexpected eof while reading",
                 "transport error for https://x/1: stream closed in another thread",
                 "transport error for https://x/1: Broken pipe",
                 "transport error for https://x/1: Connection refused - connect(2) for x:443"]
    fatal = ["HTTP 429 for https://x/1", "HTTP 404 for https://x/1", "HTTP 403 for https://x/1",
             "unreadable census: bad tsv",
             "transport error for https://x/1: SSL_connect returned=1 errno=0 state=error: certificate verify failed"]
    transient.each { |message| assert T.transient?(Nabu::FetchError.new(message)), message }
    fatal.each { |message| refute T.transient?(Nabu::FetchError.new(message)), message }
    refute T.transient?(Nabu::ParseError.new("HTTP 503 for https://x/1")), "only fetch errors are upstream's"
  end

  # -- the progress heartbeat ------------------------------------------------

  def test_a_beat_line_every_ten_requests_inside_a_slice
    universe = (1..25).map { |n| format("id%02d", n) }
    runner({ "books" => engine(universe: universe, refused: %w[id03 id04], slice: 25) }).run!

    beats = log_lines.grep(/ BEAT /)
    assert_equal 2, beats.size, "requests 10 and 20 of the 25-request slice"
    assert_match(/\A\S+Z BEAT /, beats[0])
    assert_match(%r{BEAT alpha/books #1: 10 request\(s\) this slice, \+8 held this slice, held 8, remaining 15\z},
                 beats[0])
    assert_match(%r{BEAT alpha/books #1: 20 request\(s\) this slice, \+18 held this slice, held 18, remaining 5\z},
                 beats[1])
    slice = log_lines.index { |text| text.include?(" SLICE ") }
    assert(log_lines.index(beats[1]) < slice, "the beats land before the slice's own line")
  end

  def test_every_lane_is_crawled_in_turn
    other = P::Engine.new(
      spec: spec.with(name: "pages", ledger_file: ".trickle-pages.json"), dir: File.join(@tmp, "canonical", "alpha"),
      universe: -> { %w[p q] }, held: ->(id) { @held.key?(id) },
      fetch_one: ->(id) { (@held[id] = true) && P::Outcome.new(status: :ok, evidence: {}) },
      sleeper: ->(_) {}
    )
    summary = runner({ "books" => engine(universe: %w[a b]), "pages" => other }).run!
    assert_equal %w[a b p q], @held.keys
    assert_equal 4, summary.held
    assert_equal 2, log_lines.grep(/\A\S+ START /).size
  end

  def test_each_lane_opens_with_one_pace_interval_and_the_engine_paces_between_slices
    slept = []
    sleeper = ->(seconds) { slept << seconds }
    eng = engine(universe: %w[a b c d], delay: 0.5, sleeper: sleeper)
    runner({ "books" => eng }, sleeper: sleeper).run!
    # the lane-opening pause (a restart never hits upstream sooner than the
    # declared delay after the last run's request), then one delay before
    # every request after the first — across the slice boundary too.
    assert_in_delta 0.5, slept.sum - (0.5 * 3), 1e-9
    assert(slept.all? { |seconds| seconds <= 0.5 })
  end

  def test_a_lane_with_no_declared_pace_is_refused
    assert_raises(T::Refused) { runner({ "books" => engine(universe: %w[a], delay: 0) }) }
  end

  # -- start / stop / status (the control surface) ---------------------------

  def control(alive: ->(pid) { [Process.pid, 777].include?(pid) }, spawner: nil, out: StringIO.new)
    @spawned = []
    spawner ||= lambda do |slug:, log:|
      @spawned << [slug, log]
      777
    end
    T::Control.new(paths: @paths, canonical_dir: File.join(@tmp, "canonical"), alive: alive,
                   spawner: spawner, out: out, sleeper: ->(_) {})
  end

  def test_start_detaches_a_runner_and_writes_its_pidfile
    out = StringIO.new
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.stop, "") # a stale flag from an earlier run must not stop the new one
    assert_equal 777, control(out: out).start!(engines: { "books" => engine(universe: %w[a]) })
    assert_equal [["alpha", @paths.log]], @spawned
    assert_equal "777", File.read(@paths.pid).strip
    refute File.exist?(@paths.stop)
    assert_match(/trickle alpha started \(pid 777\)/, out.string)
  end

  def test_start_refuses_a_source_without_paced_lanes
    error = assert_raises(T::Refused) { control.start!(engines: {}) }
    assert_match(/no paced_crawls lanes/, error.message)
    assert_empty @spawned
  end

  def test_start_refuses_a_second_trickle_of_the_same_source
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.pid, Process.pid.to_s)
    error = assert_raises(T::Refused) { control.start!(engines: { "books" => engine(universe: %w[a]) }) }
    assert_match(/already running \(pid #{Process.pid}\)/, error.message)
    assert_empty @spawned
  end

  def test_start_refuses_while_a_sync_or_rail_step_holds_the_fetch_lock
    Nabu::FetchLock.hold(canonical_dir: File.join(@tmp, "canonical"), slug: "alpha") do
      error = assert_raises(T::Refused) { control.start!(engines: { "books" => engine(universe: %w[a]) }) }
      assert_match(/is fetching alpha/, error.message)
    end
    assert_empty @spawned
  end

  def test_start_reports_a_runner_that_died_at_birth
    ctl = control(alive: ->(_pid) { false })
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.log, "boom: no census\n")
    error = assert_raises(T::Refused) { ctl.start!(engines: { "books" => engine(universe: %w[a]) }) }
    assert_match(/exited at once.*boom: no census/m, error.message)
  end

  def test_stop_is_idempotent_when_nothing_runs
    out = StringIO.new
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.pid, "999999") # a crashed runner's leftover
    assert_equal :idle, control(alive: ->(_) { false }, out: out).stop!
    assert_match(/no trickle running for alpha/, out.string)
    refute File.exist?(@paths.pid), "a dead pidfile is cleared"
    refute File.exist?(@paths.stop), "no flag is left for a future runner to trip on"
  end

  def test_stop_flags_a_running_trickle_and_reports_its_summary
    out = StringIO.new
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.pid, "777")
    File.write(@paths.log, "t SUMMARY alpha: 3 slice(s), +5 held, held 9, remaining 1, 1.0s — stop requested\n")
    alive = ->(_pid) { !File.exist?(@paths.stop) } # the runner exits once it sees the flag
    assert_equal :stopped, control(alive: alive, out: out).stop!(wait: 5)
    assert_match(/trickle alpha stopped \(pid 777\): t SUMMARY alpha: 3 slice\(s\)/, out.string)
  end

  def test_stop_reports_a_runner_still_finishing_its_request
    out = StringIO.new
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.pid, "777")
    assert_equal :requested, control(out: out).stop!(wait: 0)
    assert File.exist?(@paths.stop)
    assert_match(/stop requested for alpha \(pid 777\)/, out.string)
  end

  def test_status_with_no_trickles_says_so
    out = StringIO.new
    T::Control.status(dir: @paths.dir, out: out, alive: ->(_) { false })
    assert_equal "no trickles (#{@paths.dir} holds no runner state)\n", out.string
  end

  def test_status_reads_running_finished_and_died_runners
    FileUtils.mkdir_p(@paths.dir)
    dir = @paths.dir
    File.write(File.join(dir, "alpha.pid"), "777")
    File.write(File.join(dir, "alpha.log"),
               "2026-11-23T10:00:01Z START alpha/books (pid 777): held 0, remaining 6 — delay 30.0s/request, " \
               "slice 60\n2026-11-23T10:00:02Z SLICE alpha/books #1 [yield]: +2 held, held 2, remaining 4 " \
               "(2 asked, 2 request(s) in 1.0s)\n  books: report line\n")
    File.write(File.join(dir, "beta.log"),
               "2026-11-23T10:00:03Z SUMMARY beta: 4 slice(s), +6 held, held 6, remaining 0, 2.0s — cone end — " \
               "every lane exhausted\n")
    File.write(File.join(dir, "gamma.pid"), "888")
    File.write(File.join(dir, "gamma.log"),
               "2026-11-23T10:00:04Z SLICE gamma/x #1 [yield]: +1 held, held 1, remaining 9 (1 asked)\n")
    out = StringIO.new
    T::Control.status(dir: dir, out: out, alive: ->(pid) { pid == 777 })
    lines = out.string.lines(chomp: true)
    assert_match(/\Aalpha: RUNNING \(pid 777\) — held 2, remaining 4 \(as logged\); last: \S+Z SLICE/, lines[0])
    assert_match(/\Abeta: finished — stopped: cone end — every lane exhausted; held 6, remaining 0 \(as logged\); /,
                 lines[1])
    assert_match(/; last: \S+Z SUMMARY beta/, lines[1])
    assert_match(/\Agamma: DIED \(pid 888 gone, no SUMMARY line\) — held 1, remaining 9 \(as logged\); last: \S+ SLICE/,
                 lines[2])
    refute_match(/crash trace/, out.string, "an indented report line is no crash output")
  end

  def test_status_counts_held_and_remaining_from_disk_not_the_last_log_line
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.pid, "777")
    File.write(@paths.log,
               "2026-11-23T10:00:01Z START alpha/books (pid 777): held 1, remaining 5 — delay 30.0s/request, " \
               "slice 60\n")
    @held.merge!("a" => true, "b" => true, "c" => true) # the running slice has landed two more since START
    engines = { "books" => engine(universe: %w[a b c d e f]) }
    out = StringIO.new
    T::Control.status(dir: @paths.dir, out: out, alive: ->(pid) { pid == 777 },
                      counts: ->(slug) { T::Control.disk_counts(engines) if slug == "alpha" })
    assert_equal "alpha: RUNNING (pid 777) — held 3, remaining 3 (on disk); last: 2026-11-23T10:00:01Z START " \
                 "alpha/books (pid 777): " \
                 "held 1, remaining 5 — delay 30.0s/request, slice 60\n", out.string
    assert_nil T::Control.disk_counts({})
  end

  # -- the log tail: the last stamped event, the follow-up load, a crash ------

  # The real e-rara crawl end (2026-11-29), slug renamed.
  STOP_REASON = "clean stop at 927158: HTTP 503 — reduce on trouble — upstream asked the crawl to stop"
  CRAWL_END = "2026-11-29T20:46:28Z STOP alpha: #{STOP_REASON}\n" \
              "2026-11-29T20:46:28Z SUMMARY alpha: 4 slice(s), +1982 held, held 3485, remaining 19280, 275m44s — " \
              "#{STOP_REASON}\n".freeze
  TRACE = "/x/lib/nabu/ops/long_runs.rb:331:in 'Nabu::Ops::LongRuns::StepRun#drive': incompatible character " \
          "encodings: UTF-8 and BINARY (ASCII-8BIT) (Encoding::CompatibilityError)\n" \
          "\tfrom /x/lib/nabu/ops/long_runs.rb:457:in 'Nabu::Ops::LongRuns::CrawlFollowUp#load!'\n" \
          "\tfrom /x/lib/nabu/ops/trickle.rb:169:in 'Nabu::Ops::Trickle.child_main'\n" \
          "\tfrom -e:1:in '<main>'\n"

  def load_event(card_id)
    "2026-11-29T20:46:28Z LOAD alpha (run card #{card_id}) — the finished crawl loads what it fetched; " \
      "log: /x/local/runs/#{card_id}.log"
  end

  def status_of(log, alive: ->(_pid) { false })
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.log, log)
    out = StringIO.new
    T::Control.status(dir: @paths.dir, out: out, alive: alive)
    out.string.chomp
  end

  # The real shape: the crawl finished, its follow-up load completed (the
  # card reconciled to finished, exit 0), and a crash trace written after
  # the load's last step trails the log. The trace never reads as "last:".
  def test_status_reads_a_reconciled_follow_up_load_past_a_trailing_crash_trace
    cards = run_cards(alive: ->(_pid) { false })
    id = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl run x: +1982 held")
    cards.begin!(id, pid: 24_304)
    cards.reconcile!(id, finished_at: Time.utc(2026, 11, 29, 21, 9, 41), result: "load alpha done — reconciled")

    line = status_of("#{CRAWL_END}#{load_event(id)}\n#{TRACE}")
    assert_equal "alpha: finished — stopped: #{STOP_REASON}; held 3485, remaining 19280 (as logged); " \
                 "last: #{load_event(id)}; load finished, exit 0; " \
                 "a crash trace follows in the log (Encoding::CompatibilityError)", line

    out = StringIO.new
    assert_equal :idle, control(alive: ->(_) { false }, out: out).stop!
    assert_equal "no trickle running for alpha — last: #{load_event(id)}; load finished, exit 0; " \
                 "a crash trace follows in the log (Encoding::CompatibilityError)\n", out.string
  end

  def test_status_says_plainly_when_the_follow_up_load_card_is_missing_or_died
    line = status_of("#{CRAWL_END}#{load_event('20261129T204628Z-load-alpha-queued')}\n")
    assert_match(/; last: 2026-11-29T20:46:28Z LOAD alpha .*; its load card .*-load-alpha-queued is not in .*runs\z/,
                 line)

    cards = run_cards
    id = cards.queue!(kind: "load", scope: "alpha", queued_by: "crawl run x: +1 held")
    cards.begin!(id, pid: 24_304)
    line = status_of("#{CRAWL_END}#{load_event(id)}\n")
    assert_match(/; load reads died \(pid 24304 gone without its finish write\)\z/, line)
  end

  def test_status_of_a_plain_finished_crawl_states_its_stop_reason
    assert_equal "alpha: finished — stopped: #{STOP_REASON}; held 3485, remaining 19280 (as logged); last: " \
                 "#{CRAWL_END.lines.last.chomp}", status_of(CRAWL_END)
  end

  # The reason is the SUMMARY's own text after the duration — an exhausted
  # list or a spent budget reads in the runner's words, never a category.
  def test_status_states_the_reason_in_the_summarys_own_words_and_counts_from_disk
    exhausted = "2026-11-23T10:00:03Z SUMMARY alpha: 4 slice(s), +6 held, held 6, remaining 0, 2.0s — cone end — " \
                "every lane exhausted\n"
    assert_match(/\Aalpha: finished — stopped: cone end — every lane exhausted; held 6, remaining 0 \(as logged\); /,
                 status_of(exhausted))

    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.log, CRAWL_END)
    out = StringIO.new
    T::Control.status(dir: @paths.dir, out: out, alive: ->(_) { false }, counts: ->(_slug) { [3490, 19_275] })
    assert_match(/\Aalpha: finished — stopped: #{Regexp.escape(STOP_REASON)}; held 3490, remaining 19275 \(on disk\); /,
                 out.string)
  end

  def test_a_running_crawl_does_not_read_an_earlier_runs_summary_as_its_stop
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.pid, "777")
    start = "2026-11-30T08:00:00Z START alpha/books (pid 777): held 3485, remaining 19280 — " \
            "delay 30.0s/request, slice 60"
    line = status_of("#{CRAWL_END}#{start}\n", alive: ->(pid) { pid == 777 })
    assert_equal "alpha: RUNNING (pid 777) — held 3485, remaining 19280 (as logged); last: #{start}", line
  end

  def test_a_crawl_that_died_with_a_trace_reads_died_and_names_the_exception
    FileUtils.mkdir_p(@paths.dir)
    File.write(@paths.pid, "888")
    slice = "2026-11-29T18:00:00Z SLICE alpha/books #1 [yield]: +1 held, held 1, remaining 9 (1 asked)"
    line = status_of("#{slice}\n#{TRACE}")
    assert_equal "alpha: DIED (pid 888 gone, no SUMMARY line) — held 1, remaining 9 (as logged); last: #{slice}; " \
                 "a crash trace follows in the log (Encoding::CompatibilityError)", line
  end

  # -- run cards (local/runs/) --------------------------------------------------

  def run_cards(alive: ->(_pid) { true }) = Nabu::Ops::RunCards.new(dir: File.join(@tmp, "local", "runs"), alive: alive)

  def carded_runner(engines, cards: run_cards, warnings: [])
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(line) { warnings << line })
    T::Runner.new(slug: "alpha", engines: engines, paths: @paths, pid: 4242, card: recorder)
  end

  def test_the_runner_writes_a_crawl_card_from_start_to_finish
    seen = []
    cards = run_cards
    eng = engine(universe: %w[a b c], hook: ->(_id) { seen << cards.all.map(&:state) })
    carded_runner({ "books" => eng }, cards: cards).run!

    assert_equal [%w[running]] * 3, seen, "the card reads running while the crawl runs"
    card = cards.all.find { |each| each.kind == "crawl" } # beside it, the queued load (its own test)
    assert_equal ["crawl", "alpha", 4242, "finished", 0],
                 [card.kind, card.scope, card.pid, card.state, card.exit_status]
    assert_equal @paths.log, card.log
    assert_equal "owner", card.started_by
    assert_nil card.price_seconds, "the trickle announces no price"
    assert_equal T::CARD_HEARTBEAT, card.heartbeat_every
    assert_match(/\ASUMMARY alpha: .* — cone end/, card.result)
  end

  def test_a_lane_of_slow_answers_widens_the_card_heartbeat_past_one_answer
    cards = run_cards
    carded_runner({ "books" => engine(universe: %w[a], delay: 10.0, answer_seconds: 190, sleeper: ->(_) {}) },
                  cards: cards).run!
    card = cards.all.find { |each| each.kind == "crawl" }
    assert_equal 200, card.heartbeat_every, "delay + answer: one slow answer never reads as a stall"
  end

  def test_a_stopped_crawl_card_reads_stopped_and_a_fatal_one_carries_a_failing_exit_status
    cards = run_cards
    eng = engine(universe: %w[a b c d], hook: ->(id) { File.write(@paths.stop, "") if id == "b" })
    carded_runner({ "books" => eng }, cards: cards).run!
    assert_equal %w[stopped], cards.all.select { |card| card.kind == "crawl" }.map(&:state)

    FileUtils.rm_rf(cards.dir)
    eng = engine(universe: %w[x y], hook: ->(id) { raise Nabu::FetchError, "HTTP 400 for #{id}" })
    carded_runner({ "books" => eng }, cards: cards).run!
    card = cards.all.first
    assert_equal ["finished", 1], [card.state, card.exit_status]
    assert_match(/fatal: Nabu::FetchError/, card.result)
  end

  # The crawl → load follow-up, queue-only: a crawl that added payloads
  # writes a QUEUED load card for the source (no process, never started
  # by the crawl) and names it in the log before STOP/SUMMARY.
  def test_a_crawl_that_added_payloads_queues_a_load_card_and_never_starts_it
    cards = run_cards
    carded_runner({ "books" => engine(universe: %w[a b c]) }, cards: cards).run!

    crawl, load = cards.all.partition { |card| card.kind == "crawl" }.map(&:first)
    assert_equal ["queued", "alpha", nil], [load.state, load.scope, load.pid]
    assert_equal "crawl run #{crawl.id}: +3 held", load.queued_by
    queued_line = log_lines.grep(/ QUEUED /).first
    assert_match(%r{QUEUED load of alpha \(run card #{load.id}\) — start it with: bin/nabu runs start #{load.id}\z},
                 queued_line)
    assert_match(/SUMMARY alpha:/, log_lines.last, "STOP and SUMMARY stay the log's last two lines")
    assert_match(/STOP alpha:/, log_lines[-2])

    @held.clear
    FileUtils.rm_f(@paths.log)
    carded_runner({ "books" => engine(universe: %w[x y]) }, cards: cards).run!
    assert_equal [load.id], cards.all.select(&:queued?).map(&:id), "one queued load per source"
  end

  def test_a_crawl_that_added_nothing_queues_nothing
    cards = run_cards
    carded_runner({ "books" => engine(universe: %w[a b], refused: %w[a b], stop_after: 1) }, cards: cards).run!
    assert_equal %w[crawl], cards.all.map(&:kind)
    assert_empty log_lines.grep(/ QUEUED /)
    refute_match(/index refresh/, log_lines.last, "no load, nothing to heal")
  end

  # A load a crawl starts for itself never takes the whole-index pass (it
  # was not priced for one): the slice is left held, and nothing heals it
  # by itself. The SUMMARY of a crawl that queued a load names the one
  # command that does — and its reason still reads back alone.
  def test_the_summary_of_a_crawl_that_queued_a_load_names_the_heal_command
    cards = run_cards
    carded_runner({ "books" => engine(universe: %w[a b c]) }, cards: cards).run!

    summary = log_lines.last
    assert_match(/SUMMARY alpha: .* — cone end — every lane exhausted · .*whole-index pass/, summary)
    assert_match(%r{: bin/nabu index refresh alpha\z}, summary)
    assert_equal "cone end — every lane exhausted", summary[T::Control::SUMMARY_REASON_RE, 1]
  end

  # -- the unloaded backlog at every crawl end ------------------------------------

  def tracked_runner(engines, last_load:, marks: [], cards: run_cards)
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(_) {})
    tracker = Nabu::Ops::LoadBacklog::Tracker.new(marks: marks, last_load: last_load)
    T::Runner.new(slug: "alpha", engines: engines, paths: @paths, pid: 4242, card: recorder, loads: tracker)
  end

  # Fetched text an earlier crawl left unloaded (a run with no card, a
  # load that never ran) is loaded at THIS crawl's end even though this
  # run added nothing: the backlog, not the run's own yield, decides.
  def test_a_crawl_that_added_nothing_still_queues_the_load_its_source_owes
    @held["a"] = true # fetched by an earlier run, never loaded
    cards = run_cards
    summary = tracked_runner({ "books" => engine(universe: %w[a b], refused: %w[b], stop_after: 1) },
                             last_load: -> {}, cards: cards).run!

    assert_equal 0, summary.added
    assert_equal 1, summary.unloaded
    load = cards.all.find { |card| card.kind == "load" }
    assert_equal "queued", load.state
    assert_match(/: \+0 held; unloaded 1 since the last load\z/, load.queued_by)
    assert_match(/\A\S+Z BACKLOG alpha: held 1 — unloaded 1 \(never loaded\)\z/, log_lines.grep(/ BACKLOG /).first)
    assert_equal summary.load_card, load.id
  end

  # Everything held was there when the last load began: nothing is owed.
  def test_a_crawl_whose_source_is_all_loaded_queues_nothing
    @held["a"] = true
    marks = [Nabu::Ops::LoadBacklog::Mark.new(at: Time.utc(2026, 12, 1), held: 1)]
    cards = run_cards
    summary = tracked_runner({ "books" => engine(universe: %w[a b], refused: %w[b], stop_after: 1) },
                             last_load: -> { Time.utc(2026, 12, 2) }, marks: marks, cards: cards).run!

    assert_equal 0, summary.unloaded
    assert_equal %w[crawl], cards.all.map(&:kind)
    assert_match(/BACKLOG alpha: held 1 — all loaded/, log_lines.grep(/ BACKLOG /).first)
  end

  # Whatever the stop reason — here a fatal error after payloads landed —
  # the end measures the backlog and queues the load.
  def test_a_fatal_stop_still_queues_the_load_of_what_it_fetched
    eng = engine(universe: %w[a b c], hook: ->(id) { raise Nabu::FetchError, "HTTP 400 for #{id}" if id == "b" })
    cards = run_cards
    summary = tracked_runner({ "books" => eng }, last_load: -> {}, cards: cards).run!

    assert_match(/\Afatal: /, summary.stop_reason)
    assert_equal 1, summary.unloaded
    assert_equal %w[queued], cards.all.select { |card| card.kind == "load" }.map(&:state)
  end

  # A ledger it cannot read leaves the end as it was: the run's own yield.
  def test_an_unreadable_last_load_falls_back_to_what_the_run_added
    cards = run_cards
    summary = tracked_runner({ "books" => engine(universe: %w[a]) }, last_load: -> { :unknown }, cards: cards).run!
    assert_nil summary.unloaded
    assert_equal "crawl run #{cards.all.find { |c| c.kind == 'crawl' }.id}: +1 held",
                 cards.all.find { |card| card.kind == "load" }.queued_by
  end

  # -- the periodic load while the crawl runs ---------------------------------------

  # A rule small enough for a test cone: 2 payloads, any share, 1 hour.
  SMALL_RULE = Nabu::PacedCrawl::LoadRule.new(min_payloads: 2, share: 0.5, min_interval: 3600)

  # The loader stands in for the crawl's own load (CrawlFollowUp): it
  # records what it was handed and what the crawl had fetched by then, and
  # stamps the run ledger's last load (+last+) at the clock's now.
  def periodic_runner(eng, last:, clock:, cards: run_cards, loads: [], **seams)
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(_) {})
    # Held nothing just before the last load: the measure is exact.
    marks = [Nabu::Ops::LoadBacklog::Mark.new(at: last[0] - 1, held: 0)]
    tracker = Nabu::Ops::LoadBacklog::Tracker.new(marks: marks, last_load: -> { last[0] })
    loader = lambda do |card_id:, unloaded:|
      loads << [card_id, unloaded, @held.keys.dup]
      last[0] = clock[0]
      :loaded
    end
    T::Runner.new(slug: "alpha", engines: { "books" => eng }, paths: @paths, pid: 4242, card: recorder,
                  loads: tracker, loader: loader, now: -> { clock[0] }, **seams)
  end

  # -- the periodic load knows its price (the load's scaled price) -----------
  # A periodic load pauses the crawl for its whole run; the rule now reads
  # the load's SCALED price (LongRuns.load_price — parse scaled by the
  # backlog, the index step by the rows it adds) before it starts one.

  Price = Nabu::Ops::LongRuns::Price

  def priced_periodic(price, **seams)
    clock = [Time.utc(2026, 12, 8, 12)]
    loads = []
    asked = []
    eng = engine(universe: %w[a b c d], periodic_load: SMALL_RULE, hook: ->(_id) { clock[0] += 1 })
    pricer = lambda do |unloaded|
      asked << unloaded
      price
    end
    periodic_runner(eng, last: [clock[0] - 7200], clock: clock, loads: loads, pricer: pricer, **seams).run!
    [loads, asked, log_lines]
  end

  def test_a_priced_periodic_load_runs_and_says_its_price
    loads, asked, lines = priced_periodic(Price.new(seconds: 90, note: "ledger: scaled"))

    assert_equal 1, loads.size
    assert_equal [2], asked, "priced for the backlog it would load"
    assert_match(/LOAD-PAUSE alpha: .*\(the declared periodic load\); priced ~1m30s \(ledger: scaled\); fetching /,
                 lines.grep(/LOAD-PAUSE/).first)
  end

  # A shadow is never a between-slices pause: the whole index rebuilt for
  # a sliver of backlog is the 2026-12-08 wellcome load's shape.
  def test_a_periodic_load_whose_index_step_rebuilds_the_whole_index_is_deferred
    price = Price.new(seconds: 9_000, note: "ledger: ... INCLUDING the whole-index shadow", whole_index: true)
    loads, _asked, lines = priced_periodic(price)

    assert_empty loads, "no load between slices"
    deferred = lines.grep(/LOAD-DEFERRED alpha: /).first
    assert_match(/its index step rebuilds the whole index/, deferred)
    assert_match(/the backlog loads at the crawl's end/, deferred)
    refute(lines.any? { |text| text.include?("QUEUED load") && text.include?("LOAD-PAUSE") })
  end

  def guarded(hours:, clock:)
    id = approved_crawl(hours: hours)
    lambda do |run_id|
      Nabu::Ops::RunApprovals::Guard.begin!(approvals: approvals, approval_id: id, run_id: run_id, pid: 4242,
                                            clock: -> { clock.first })
    end
  end

  def test_a_periodic_load_priced_past_the_approvals_hours_left_is_deferred
    factory = guarded(hours: 1, clock: [0.0])
    loads, _asked, lines = priced_periodic(Price.new(seconds: 7_200, note: "ledger: scaled"),
                                           approval_id: "x", guard_factory: factory)

    assert_empty loads
    assert_match(/priced ~2h \(ledger: scaled\), more than the 60m00s its approval.s hours limit leaves/,
                 lines.grep(/LOAD-DEFERRED/).first)
  end

  def test_an_unpriced_periodic_load_under_an_hours_limit_is_deferred_and_without_one_runs
    unpriced = Price.new(seconds: nil, note: "unpriced — the index step cannot be scaled (why)")
    loads, _asked, lines = priced_periodic(unpriced, approval_id: "x", guard_factory: guarded(hours: 1, clock: [0.0]))
    assert_empty loads
    assert_match(/unpriced — the index step cannot be scaled \(why\) — it cannot be shown to fit the 60m00s/,
                 lines.grep(/LOAD-DEFERRED/).first)

    @held.clear
    FileUtils.rm_rf(File.join(@tmp, "canonical"))
    loads, = priced_periodic(unpriced)
    assert_equal 1, loads.size, "no limit to overrun: the load's own steps price and supervise themselves"
  end

  def test_a_long_crawl_loads_between_slices_past_its_threshold_then_crawls_on
    clock = [Time.utc(2026, 12, 8, 12)]
    last = [clock[0] - 7200] # loaded two hours ago, holding nothing then
    loads = []
    tick = ->(_id) { clock[0] += 1 }
    eng = engine(universe: %w[a b c d e f], periodic_load: SMALL_RULE, hook: tick)
    summary = periodic_runner(eng, last: last, clock: clock, loads: loads).run!

    assert_equal 1, loads.size, "one load: the next one waits its interval"
    card_id, unloaded, fetched = loads.first
    assert_equal [2, %w[a b]], [unloaded, fetched], "the load ran after the first slice, before any further fetch"
    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_equal 6, @held.size, "the crawl went on after its load"
    lines = log_lines
    pause = lines.index { |text| text.match?(/ LOAD-PAUSE alpha: /) }
    resume = lines.index { |text| text.match?(/ RESUME alpha: /) }
    assert pause && resume && pause < resume
    assert_match(/LOAD-PAUSE alpha: unloaded 2 since the last load .* — at least 2 \(the declared periodic load\); /,
                 lines[pause])
    assert_match(/RESUME alpha: the load returned loaded — fetching continues/, lines[resume])
    assert_match(/QUEUED load of alpha \(run card #{card_id}\)/, lines[pause - 1])
    assert_equal 4, summary.unloaded, "c..f landed after the load began"
  end

  def test_no_periodic_load_below_the_threshold_or_without_a_declared_rule
    clock = [Time.utc(2026, 12, 8, 12)]
    loads = []
    rule = Nabu::PacedCrawl::LoadRule.new(min_payloads: 10, share: 0.5, min_interval: 3600)
    eng = engine(universe: %w[a b c d], periodic_load: rule)
    periodic_runner(eng, last: [clock[0] - 7200], clock: clock, loads: loads).run!
    assert_empty loads, "4 unloaded never reached 10"

    @held.clear
    FileUtils.rm_rf(File.join(@tmp, "canonical"))
    eng = engine(universe: %w[a b c d], periodic_load: nil)
    periodic_runner(eng, last: [clock[0] - 7200], clock: clock, loads: loads).run!
    assert_empty loads, "no declared rule: the crawl loads at its end only"
  end

  def test_no_periodic_load_inside_the_interval_since_the_last_load
    clock = [Time.utc(2026, 12, 8, 12)]
    loads = []
    eng = engine(universe: %w[a b c d], periodic_load: SMALL_RULE)
    periodic_runner(eng, last: [clock[0] - 60], clock: clock, loads: loads).run!
    assert_empty loads
  end

  def test_an_unwritable_card_directory_never_fails_the_crawl
    FileUtils.mkdir_p(File.join(@tmp, "local"))
    File.write(File.join(@tmp, "local", "runs"), "a file where the card directory should be")
    warnings = []
    summary = carded_runner({ "books" => engine(universe: %w[a b]) }, warnings: warnings).run!

    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_equal 2, @held.size
    assert_equal 1, warnings.size
    assert_match(/\Arun card: could not write/, warnings.first)
  end

  def test_start_consults_the_overlap_table_over_the_live_run_cards
    cards = run_cards
    cards.start!(kind: "crawl", scope: "alpha", pid: 999, started_by: "owner")
    ctl = T::Control.new(paths: @paths, canonical_dir: File.join(@tmp, "canonical"), alive: ->(_) { false },
                         spawner: ->(**) { flunk "no spawn on a refusal" }, out: StringIO.new,
                         sleeper: ->(_) {}, cards: cards)
    error = assert_raises(T::Refused) { ctl.start!(engines: { "books" => engine(universe: %w[a]) }, settle: 0) }
    assert_match(/a crawl of alpha is running \(pid 999, run card .*\) — one fetcher per source/, error.message)
  end

  def test_start_is_admitted_beside_a_live_rebuild_card
    cards = run_cards
    cards.start!(kind: "rebuild", scope: "corpus", pid: 999, started_by: "owner")
    ctl = T::Control.new(paths: @paths, canonical_dir: File.join(@tmp, "canonical"),
                         alive: ->(pid) { pid == 777 }, spawner: ->(**) { 777 }, out: StringIO.new,
                         sleeper: ->(_) {}, cards: cards)
    assert_equal 777, ctl.start!(engines: { "books" => engine(universe: %w[a]) }, settle: 0)
  end

  # -- a crawl under a written approval (Ops::RunApprovals) ---------------------

  def approvals = Nabu::Ops::RunApprovals.new(dir: File.join(@tmp, "local", "config", "run_requests"))

  def approved_crawl(hours:)
    RunRequestSeed.answered!(approvals, kind: "crawl", scope: "alpha", hours: hours, words: "crawl alpha for a while")
  end

  def test_a_crawl_under_an_approval_stops_itself_at_its_hours_and_records_them
    id = approved_crawl(hours: 1)
    clock = [0.0]
    cards = run_cards
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(_) {})
    factory = lambda do |run_id|
      Nabu::Ops::RunApprovals::Guard.begin!(approvals: approvals, approval_id: id, run_id: run_id, pid: 4242,
                                            clock: -> { clock.first })
    end
    eng = engine(universe: %w[a b c d e f], hook: ->(asked) { clock[0] = 3600.0 if asked == "b" })
    summary = T::Runner.new(slug: "alpha", engines: { "books" => eng }, paths: @paths, pid: 4242, card: recorder,
                            approval_id: id, guard_factory: factory).run!

    reason = "limit reached — hours: this run's 1h under request #{id} is spent"
    assert_equal reason, summary.stop_reason
    assert_equal %w[a b], @held.keys, "the request in flight finished; the limit stopped the next one"
    crawl = cards.all.find { |card| card.kind == "crawl" }
    assert_equal ["stopped", 0, id], [crawl.state, crawl.exit_status, crawl.approval]
    # The crawl queued a load of what it fetched: the reason, then the
    # heal note naming the command for a slice that load leaves held.
    assert_match(%r{— #{Regexp.escape(reason)} · #{Regexp.escape(T::Control::HEAL_NOTE)}bin/nabu index refresh alpha\z},
                 crawl.result)
    assert_equal reason, crawl.result[T::Control::SUMMARY_REASON_RE, 1]
    entry = approvals.find(id).runs.first
    assert_equal [crawl.id, "stopped", 3600.0], [entry.id, entry.ending, entry.spent_seconds]
  end

  def test_a_crawl_whose_approval_admits_no_run_ends_refused
    id = approved_crawl(hours: 1)
    approvals.answer_no!(id, started_by: "owner", terminal: true)
    factory = lambda do |run_id|
      Nabu::Ops::RunApprovals::Guard.begin!(approvals: approvals, approval_id: id, run_id: run_id, pid: 4242)
    end
    cards = run_cards
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(_) {})
    summary = T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: %w[a]) }, paths: @paths,
                            pid: 4242, card: recorder, approval_id: id, guard_factory: factory).run!
    assert_match(/\Arefused under approval #{id}: #{id} ended on \d{4}-\d\d-\d\d: cancelled/, summary.stop_reason)
    assert_empty @held
    card = cards.all.first
    assert_equal ["finished", 1], [card.state, card.exit_status]
  end

  def test_the_start_hands_the_approval_to_the_child
    spawned = []
    ctl = T::Control.new(paths: @paths, canonical_dir: File.join(@tmp, "canonical"),
                         alive: ->(pid) { pid == 777 }, spawner: lambda { |**args|
                           spawned << args
                           777
                         }, out: StringIO.new, sleeper: ->(_) {}, cards: run_cards)
    ctl.start!(engines: { "books" => engine(universe: %w[a]) }, settle: 0, approval: "20261129-crawl-alpha")
    assert_equal "20261129-crawl-alpha", spawned.first[:approval]
  end

  # A crawl the loop starts unasked (the ask rule let it through): the
  # child is handed its limit in the approval's place ("limit:SECONDS")
  # and its price, which its run card records.
  def test_the_unasked_start_hands_the_limit_and_the_price_to_the_child
    spawned = []
    ctl = T::Control.new(paths: @paths, canonical_dir: File.join(@tmp, "canonical"),
                         alive: ->(pid) { pid == 777 }, spawner: lambda { |**args|
                           spawned << args
                           777
                         }, out: StringIO.new, sleeper: ->(_) {}, cards: run_cards)
    ctl.start!(engines: { "books" => engine(universe: %w[a]) }, settle: 0, approval: "limit:9000", started_by: "loop",
               price_seconds: 3_000.0, price_note: "crawl: books 1,000 × 3 s declared delay")
    assert_equal({ slug: "alpha", log: @paths.log, approval: "limit:9000", started_by: "loop", price_seconds: 3_000.0,
                   price_note: "crawl: books 1,000 × 3 s declared delay" }, spawned.first)
  end

  # The spawn's argument list carries the price after the starter; the
  # child reads the limit back as a transient guard (no request: nothing
  # written, no alarm) and the price for its card.
  def test_the_child_s_arguments_carry_the_limit_and_the_price
    assert_equal ["alpha", "limit:9000", "loop", "3000.0", "crawl: the pace"],
                 T.spawn_args(slug: "alpha", approval: "limit:9000", started_by: "loop", price_seconds: 3_000.0,
                              price_note: "crawl: the pace")
    assert_equal ["alpha", "", "owner"], T.spawn_args(slug: "alpha", approval: nil, started_by: "owner")
    assert_equal %w[alpha x], T.spawn_args(slug: "alpha", approval: "x", started_by: nil)
    assert_equal 9_000.0, T.transient_seconds("limit:9000")
    assert_nil T.transient_seconds("20261129-crawl-alpha")
    assert_nil T.transient_seconds(nil)
  end

  # The crawl runner honours a wall-clock limit with no request behind
  # it: the transient guard is asked at every stop check, the request in
  # flight finishes, the next is not made — a clean stop the next start
  # resumes from (the ledger keeps what was fetched). Its card reads
  # stopped, started by the loop under no request, with its price.
  def test_an_unasked_crawl_stops_cleanly_at_its_transient_limit_and_its_card_carries_the_price
    clock = [0.0]
    cards = run_cards
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(_) {})
    eng = engine(universe: %w[a b c d e f], hook: ->(asked) { clock[0] = 9_000.0 if asked == "b" })
    summary = T::Runner.new(slug: "alpha", engines: { "books" => eng }, paths: @paths, pid: 4242, card: recorder,
                            guard_factory: T.transient_guard_factory(9_000.0, clock: -> { clock.first }),
                            started_by: "loop", price_seconds: 3_000.0, price_note: "crawl: the pace").run!
    reason = "limit reached — hours: this run's 2h30m under the loop's own limit (3x its price) is spent"
    assert_equal reason, summary.stop_reason
    assert_equal %w[a b], @held.keys, "the request in flight finished; the limit stopped the next one"
    crawl = cards.all.find { |card| card.kind == "crawl" }
    assert_equal ["stopped", 0, "loop", nil, 3_000.0, "crawl: the pace"],
                 [crawl.state, crawl.exit_status, crawl.started_by, crawl.approval, crawl.price_seconds,
                  crawl.price_note]
    assert_includes log_lines.join("\n"), "UNASKED alpha: started by the loop without asking — priced ~50m " \
                                          "(crawl: the pace); stopped cleanly at its limit, 2h30m"
    refute Dir.exist?(File.join(@tmp, "local", "config", "run_requests")), "a transient guard writes nothing"
    resumed = engine(universe: %w[a b c d e f])
    T::Runner.new(slug: "alpha", engines: { "books" => resumed }, paths: @paths, pid: 4242).run!
    assert_equal %w[a b c d e f], @held.keys, "the next start resumes where the limit stopped it"
  end

  # The detached child has no terminal: its starter rides the spawn's
  # arguments (the approval's place empty when there is none), and a
  # spawn that names none, or names anything but the owner, is the loop.
  def test_the_child_s_starter_rides_its_spawn_and_is_never_raised
    spawned = []
    ctl = T::Control.new(paths: @paths, canonical_dir: File.join(@tmp, "canonical"),
                         alive: ->(pid) { pid == 777 }, spawner: lambda { |**args|
                           spawned << args
                           777
                         }, out: StringIO.new, sleeper: ->(_) {}, cards: run_cards)
    ctl.start!(engines: { "books" => engine(universe: %w[a]) }, settle: 0, started_by: "owner")
    assert_equal({ slug: "alpha", log: @paths.log, started_by: "owner" }, spawned.first)
    assert_equal "owner", T.child_starter("owner")
    assert_equal "loop", T.child_starter("loop")
    assert_equal "loop", T.child_starter(nil), "a spawn naming no starter is the loop's"
    assert_equal "loop", T.child_starter("anyone")
  end

  # The child records the starter it was handed, whoever reads the
  # terminal; and an answered crawl that reports its cone exhausted ends
  # its request succeeded (a request is one job).
  def test_a_crawl_records_its_handed_starter_and_ends_its_request_at_the_cone_end
    id = approved_crawl(hours: 5)
    cards = run_cards
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(_) {})
    factory = lambda do |run_id|
      Nabu::Ops::RunApprovals::Guard.begin!(approvals: approvals, approval_id: id, run_id: run_id, pid: 4242,
                                            clock: -> { 0.0 })
    end
    summary = T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: %w[a b]) }, paths: @paths,
                            pid: 4242, card: recorder, approval_id: id, guard_factory: factory,
                            started_by: "loop").run!
    assert_equal T::CONE_END, summary.stop_reason
    assert_equal "loop", cards.all.find { |card| card.kind == "crawl" }.started_by
    request = approvals.find(id)
    assert_equal ["ended", "succeeded", "the crawl reported its cone exhausted"],
                 [request.state, request.outcome, request.outcome_note]
    assert_match(/\ASUMMARY alpha: /, request.result, "the run card's result line rides the request")
  end

  # -- an approved crawl outlasts a lost network (the recovery ladder) ----------
  # A crawl under an approval in force, with pages remaining, does not stop
  # on a run of failed name lookups or connection failures (the box asleep
  # or offline): past the ten short retries it waits a ladder of longer
  # waits and resumes by itself; every wait and the final give-up reach
  # the log and the run card. Never on upstream's own answers (a 5xx, a
  # 429, a refusal), never past a spent approval.

  LOOKUP = "transport error for https://up.example/b: Failed to open TCP connection to up.example:443 " \
           "(getaddrinfo(3): nodename nor servname provided, or not known)"

  # A runner under a fresh approval of +hours+; its guard reads +clock+,
  # which the sleeper advances, so waits spend the approval's hours (its
  # progress write is not ticked: hours of fake waiting in 1 s steps).
  def approved_runner(eng, hours:, clock:, cards: run_cards, alarm: nil)
    id = approved_crawl(hours: hours)
    recorder = Nabu::Ops::RunCards::Recorder.new(cards: cards, warn: ->(_) {})
    factory = lambda do |run_id|
      Nabu::Ops::RunApprovals::Guard.begin!(approvals: approvals, approval_id: id, run_id: run_id, pid: 4242,
                                            clock: -> { clock[0] }, tick: Float::INFINITY)
    end
    sleeper = ->(seconds) { clock[0] += seconds }
    T::Runner.new(slug: "alpha", engines: { "books" => eng }, paths: @paths, pid: 4242, card: recorder,
                  approval_id: id, guard_factory: factory, sleeper: sleeper, alarm: alarm)
  end

  # The owner's alarm: counts its rings, answers the line the log takes.
  class Alarm
    attr_reader :rings

    def initialize = @rings = 0

    def ring!
      @rings += 1
      "the owner's alarm rang (stand-in)"
    end
  end

  # A crawl under a run request rings the owner's alarm once at EVERY end
  # — a give-up with pages left, its cone's end, its hours limit, a stop
  # asked — with an ALARM line, after its outcome is on the request; a
  # crawl under no request never rings.
  def test_a_crawl_under_a_request_rings_the_owner_once_at_every_end
    alarm = Alarm.new
    approved_runner(engine(universe: %w[a b c], hook: flaky("b", 99, LOOKUP)), hours: 100, clock: [0.0],
                                                                               alarm: alarm).run!
    assert_equal 1, alarm.rings
    assert_match(/ALARM alpha: stopped with 2 page\(s\) left under request \S+ \(.*\) — the owner's alarm rang/,
                 log_lines.grep(/ ALARM /).first)

    ends = Alarm.new
    approved_runner(engine(universe: %w[a b]), hours: 100, clock: [0.0], alarm: ends).run!
    assert_match(/ALARM alpha: ended with nothing left under request \S+ \(#{Regexp.escape(T::CONE_END)}\)/,
                 log_lines.grep(/ ALARM /).last)
    assert_equal "succeeded", approvals.all.max_by { |card| card.number.to_i }.outcome,
                 "the outcome is written before the alarm rings"
    clock = [0.0]
    approved_runner(engine(universe: %w[a b c d], hook: ->(id) { clock[0] = 3600.0 if id == "b" }), hours: 1,
                                                                                                    clock: clock,
                                                                                                    alarm: ends).run!
    FileUtils.touch(@paths.stop)
    approved_runner(engine(universe: %w[e f]), hours: 100, clock: [0.0], alarm: ends).run!
    FileUtils.rm_f(@paths.stop)
    assert_equal 3, ends.rings, "cone end, an hours limit and a stop asked each ring once"

    quiet = Alarm.new
    T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: %w[g h], hook: flaky("g", 99)) },
                  paths: @paths, pid: 4242, alarm: quiet, sleeper: ->(_) {}).run!
    assert_equal 0, quiet.rings, "a crawl under no request never rings"
  end

  # The alarm the box's settings overlay names: an argv list or one
  # string; none set rings nothing and says so; a spawn failure is a line.
  def test_the_owner_alarm_is_the_box_s_own_command
    spawned = []
    alarm = Nabu::Ops::OwnerAlarm.new(command: ["/opt/bell", "sticky"], spawner: ->(argv) { (spawned << argv) && 42 })
    assert_equal "the owner's alarm rang (bell, pid 42)", alarm.ring!
    assert_equal [%w[/opt/bell sticky]], spawned
    Nabu::Ops::OwnerAlarm.new(command: "/opt/bell sticky", spawner: ->(argv) { (spawned << argv) && 1 }).ring!
    assert_equal ["/opt/bell", "sticky"], spawned.last, "one string is split on spaces"
    assert_equal "no alarm command set (settings: alarm.command) — nothing rang",
                 Nabu::Ops::OwnerAlarm.new(command: nil).ring!
    failing = Nabu::Ops::OwnerAlarm.new(command: ["/nope"], spawner: ->(_) { raise Errno::ENOENT, "/nope" })
    assert_match(/\Athe owner's alarm could not ring \(Errno::ENOENT: /, failing.ring!)

    local = File.join(@tmp, "local-alarm")
    FileUtils.mkdir_p(File.join(local, "config"))
    File.write(File.join(local, "config", "settings.yml"), YAML.dump("alarm" => { "command" => ["/opt/bell"] }))
    assert Nabu::Ops::OwnerAlarm.for(local, spawner: ->(_) { 7 }).configured?
    refute Nabu::Ops::OwnerAlarm.for(File.join(@tmp, "nowhere")).configured?
  end

  def crawl_card(cards) = cards.all.find { |card| card.kind == "crawl" }

  def test_an_approved_crawl_waits_out_a_lost_network_on_the_recovery_ladder_and_resumes
    clock = [0.0]
    cards = run_cards
    notes = []
    hook = flaky("b", 12, LOOKUP)
    eng = engine(universe: %w[a b c d], hook: lambda { |id|
      notes << crawl_card(cards)&.note if id == "b"
      hook.call(id)
    })
    summary = approved_runner(eng, hours: 100, clock: clock, cards: cards).run!

    assert_equal "cone end — every lane exhausted", summary.stop_reason
    assert_equal %w[a b c d], @held.keys.sort, "the lane resumed by itself once the network came back"
    assert_equal 9, log_lines.grep(/ RETRY /).size, "the ten short tries first, as before"
    recovers = log_lines.grep(/ RECOVER /)
    assert_equal 3, recovers.size
    assert_match(%r{RECOVER alpha/books: name lookup or connection failure 10 times running \(.*getaddrinfo.*\) — },
                 recovers[0])
    assert_match(%r{ — waiting 30m00s \(recovery wait 1/5 under approval \S+\), then resuming the lane\z}, recovers[0])
    assert_match(%r{waiting 60m00s \(recovery wait 2/5 }, recovers[1])
    assert_match(%r{waiting 120m00s \(recovery wait 3/5 }, recovers[2])
    assert_match(%r{\Arecovery wait 3/5: waiting 120m00s}, notes.last, "the card says the crawl is waiting, and why")
    assert_nil crawl_card(cards).note, "an answered request clears the waiting note"
    assert_equal ["finished", 0], [crawl_card(cards).state, crawl_card(cards).exit_status]
  end

  def test_an_approved_crawl_gives_up_after_the_last_recovery_wait_and_says_so
    clock = [0.0]
    cards = run_cards
    eng = engine(universe: %w[a b c], hook: flaky("b", 99, LOOKUP))
    summary = approved_runner(eng, hours: 100, clock: clock, cards: cards).run!

    assert_match(/\Afatal: Nabu::FetchError: .*getaddrinfo.* \(10 consecutive transient failures, then 5 recovery /,
                 summary.stop_reason)
    assert_match(/, then 5 recovery waits over 930m00s — giving up\)\z/, summary.stop_reason)
    waits = log_lines.grep(/ RECOVER /).map { |text| text[/waiting (\S+) /, 1] }
    assert_equal %w[30m00s 60m00s 120m00s 240m00s 480m00s], waits
    assert_match(%r{GIVE-UP alpha/books: name lookup or connection failure persists after 5 recovery waits},
                 log_lines.grep(/ GIVE-UP /).first)
    card = crawl_card(cards)
    assert_equal ["finished", 1], [card.state, card.exit_status]
    assert_match(/\Agave up: name lookup or connection failure persists after 5 recovery waits/, card.note)
  end

  def test_the_recovery_ladder_never_runs_on_upstreams_answers_without_an_approval_or_past_its_hours
    # a reset connection under an approval: upstream answering is no lost network
    summary = approved_runner(engine(universe: %w[a b c], hook: flaky("b", 99)), hours: 100, clock: [0.0]).run!
    assert_match(/\(10 consecutive transient failures — giving up\)\z/, summary.stop_reason)
    assert_empty log_lines.grep(/ RECOVER /)

    # a refusal (403) or a rate limit under an approval: fatal at once, as before
    FileUtils.rm_f(@paths.log)
    @held.clear
    summary = approved_runner(engine(universe: %w[a b], hook: flaky("b", 1, "HTTP 403 for https://up.example/b")),
                              hours: 100, clock: [0.0]).run!
    assert_match(/\Afatal: Nabu::FetchError: HTTP 403/, summary.stop_reason)
    assert_empty log_lines.grep(/ RETRY | RECOVER /)

    # a lost network without an approval: the owner's own run stops at ten, as before
    FileUtils.rm_f(@paths.log)
    @held.clear
    summary = runner({ "books" => engine(universe: %w[a b c], hook: flaky("b", 99, LOOKUP)) }).run!
    assert_match(/\(10 consecutive transient failures — giving up\)\z/, summary.stop_reason)
    assert_empty log_lines.grep(/ RECOVER /)
  end

  def test_an_approval_whose_hours_cannot_cover_the_next_wait_ends_the_crawl_instead
    clock = [0.0]
    summary = approved_runner(engine(universe: %w[a b c], hook: flaky("b", 99, LOOKUP)), hours: 2.5,
                                                                                         clock: clock).run!

    assert_match(/\(10 consecutive transient failures, then 1 recovery wait over 30m00s — giving up: /,
                 summary.stop_reason)
    assert_match(/: the next wait \(60m00s\) is longer than the \S+ its approval's hours leave\)\z/,
                 summary.stop_reason)
    assert_equal 1, log_lines.grep(/ RECOVER /).size
  end

  def test_a_spent_approval_ends_the_waiting_as_its_limit
    clock = [0.0]
    summary = approved_runner(engine(universe: %w[a b c], hook: flaky("b", 99, LOOKUP)), hours: 0.5,
                                                                                         clock: clock).run!
    assert_match(/\Alimit reached — hours: this run's .* under request \S+ is spent\z/, summary.stop_reason)
    assert_empty log_lines.grep(/ RECOVER /), "the limit ended the waiting; nothing retried past it"
  end

  def test_the_lost_network_classifier
    lost = [LOOKUP,
            "transport error for https://x/1: Failed to open TCP connection to x:443 (Connection refused - " \
            "connect(2) for \"x\" port 443)",
            "transport error for https://x/1: getaddrinfo: Name or service not known",
            "transport error for https://x/1: Failed to open TCP connection to x:443 (Network is unreachable)",
            "transport error for https://x/1: No route to host"]
    upstream = ["HTTP 503 for https://x/1", "HTTP 429 for https://x/1", "HTTP 403 for https://x/1",
                "transport error for https://x/1: Connection reset by peer - SSL_connect",
                "transport error for https://x/1: execution expired"]
    lost.each { |message| assert T.network_lost?(Nabu::FetchError.new(message)), message }
    upstream.each { |message| refute T.network_lost?(Nabu::FetchError.new(message)), message }
    refute T.network_lost?(Nabu::ParseError.new(LOOKUP)), "only fetch errors"
  end

  # -- crawl positions across boxes ---------------------------------------------

  def positions = Nabu::Ops::CrawlPositions.new(dir: @paths.dir)

  # The fake runner (pid 777) lives once spawned; nothing else does.
  def positioned_control
    @spawned = []
    T::Control.new(paths: @paths, canonical_dir: File.join(@tmp, "canonical"),
                   alive: ->(pid) { pid == 777 && !@spawned.empty? },
                   spawner: lambda { |slug:, log:|
                     @spawned << [slug, log]
                     777
                   }, out: StringIO.new, sleeper: ->(_) {}, positions: positions)
  end

  def test_the_runner_records_where_it_stopped_as_this_boxs_newest_position
    T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: %w[a b c d]) }, paths: @paths, pid: 4242,
                  positions: positions).run!

    mark = positions.seen("alpha")
    assert_equal [4, 4], [mark.held, mark.settled]
  end

  def test_a_start_from_a_position_older_than_one_this_box_has_seen_is_refused
    T::Runner.new(slug: "alpha", engines: { "books" => engine(universe: %w[a b c d]) }, paths: @paths, pid: 4242,
                  positions: positions).run!
    # An older copy restored over the tree: two payloads, not four.
    @held.delete("c")
    @held.delete("d")

    error = assert_raises(T::Refused) do
      positioned_control.start!(engines: { "books" => engine(universe: %w[a b c d e]) }, settle: 0)
    end
    assert_match(/alpha: the crawl position here \(held 2, settled 2.*\) is OLDER than one this box has /,
                 error.message)
    assert_match(/already seen \(held 4, settled 4/, error.message)
    assert_empty @spawned, "nothing was started"

    @held["c"] = true
    @held["d"] = true
    @held["e"] = true
    assert_equal 777, positioned_control.start!(engines: { "books" => engine(universe: %w[a b c d e f]) }, settle: 0)
    assert_equal 5, positions.seen("alpha").held, "a newer copy starts, and its position becomes the mark"
  end
end
