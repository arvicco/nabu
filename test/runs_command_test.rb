# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu runs close-stale` — closes ledger run rows still "running" past the
# health stale threshold (killed runs nobody noticed) as "abandoned",
# through the RunRecorder gateway. --dry-run lists them and writes nothing.
# Every case runs against a throwaway ledger.
class RunsCommandTest < Minitest::Test
  STALE = Nabu::Health::Invariants::STALE_OPEN_RUN_SECONDS

  def test_dry_run_lists_the_stale_rows_and_writes_nothing
    with_runs_env do |config, ledger|
      seed(ledger)
      out, err, status = with_config(config) { run_cli(%w[runs close-stale --dry-run]) }
      assert_nil status, err
      assert_match(/would close 2 stale run rows/, out)
      assert_match(/dead\s+sync\s+\d{4}-\d{2}-\d{2} \d{2}:\d{2}/, out)
      assert_match(/older\s+rebuild/, out)
      refute_match(/live/, out)
      assert_match(/dry run — nothing written/, out)
      assert_equal 3, ledger[:runs].where(status: "running").count
    end
  end

  # The dry run is the look-before-write: it must not migrate the ledger
  # either (a ledger migrated ahead of an older checkout's migration files
  # refuses that checkout's every later open).
  def test_dry_run_never_migrates_the_ledger
    Dir.mktmpdir("nabu-runs-cli") do |root|
      config = runs_config(root)
      FileUtils.mkdir_p(File.dirname(config.history_path))
      db = Nabu::Store::Ledger.connect(config.history_path)
      require "sequel/extensions/migration"
      Sequel::Migrator.run(db, Nabu::Store::Ledger::MIGRATIONS_DIR, target: 11)
      db[:runs].insert(source_slug: "dead", kind: "sync", started_at: Time.now - STALE - 60, status: "running")
      db.disconnect

      out, err, status = with_config(config) { run_cli(%w[runs close-stale --dry-run]) }
      assert_nil status, err
      assert_match(/would close 1 stale run row\b/, out)
      db = Nabu::Store::Ledger.connect(config.history_path)
      assert_equal 11, db[:schema_info].get(:version)
      db.disconnect
    end
  end

  def test_close_stale_abandons_the_stale_rows_and_names_them
    with_runs_env do |config, ledger|
      seed(ledger)
      out, err, status = with_config(config) { run_cli(%w[runs close-stale]) }
      assert_nil status, err
      assert_match(/closed 2 stale run rows "abandoned"/, out)
      assert_match(/dead\s+sync/, out)
      assert_equal(%w[dead older], ledger[:runs].where(status: "abandoned").select_order_map(:source_slug))
      assert_equal ["live"], ledger[:runs].where(status: "running").select_map(:source_slug)

      out, = with_config(config) { run_cli(%w[runs close-stale]) }
      assert_match(/no stale run rows/, out, "a re-run finds nothing left to close")
    end
  end

  def test_without_a_ledger_it_says_so_and_creates_nothing
    Dir.mktmpdir("nabu-runs-cli") do |root|
      config = runs_config(root)
      out, _err, status = with_config(config) { run_cli(%w[runs close-stale]) }
      assert_nil status
      assert_match(/no ledger/, out)
      refute_path_exists config.history_path
    end
  end

  # -- the run cards: `nabu runs` / `nabu runs show ID` / --json ------------

  def with_cards_env
    Dir.mktmpdir("nabu-runs-cards") do |root|
      config = runs_config(root)
      cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir))
      yield config, cards
    end
  end

  def test_runs_lists_live_runs_first_with_died_computed_at_read_time
    with_cards_env do |config, cards|
      done = cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner",
                          price_seconds: 5400, price_note: "preflight")
      cards.finish!(done, state: "finished", exit_status: 0, result: "rebuild COMPLETED")
      dead = cards.start!(kind: "crawl", scope: "ghost", pid: reaped_pid, started_by: "owner")
      live = cards.start!(kind: "crawl", scope: "wellcome", pid: Process.pid, started_by: "loop",
                          log: "/logs/wellcome.log")

      out, err, status = with_config(config) { run_cli(%w[runs]) }

      assert_nil status, err
      lines = out.lines(chomp: true)
      assert_match(%r{\Aruns \(.*local/runs\): 1 live, 0 queued, 2 ended\z}, lines.first)
      body = lines.drop(1).reject(&:empty?)
      assert_match(/\A  running\s+crawl\s+wellcome\s+pid #{Process.pid}\s+.*by loop/, body[0])
      assert_includes body[0], live
      assert(body.any? { |line| line.match?(/\A  died\s+crawl\s+ghost/) && line.include?(dead) })
      assert(body.any? { |line| line.match?(/\A  finished\s+rebuild\s+corpus/) && line.include?("exit 0") })
    end
  end

  # A live crawl waiting out a lost network says so under its line.
  def test_a_live_runs_note_is_listed_under_it
    with_cards_env do |config, cards|
      live = cards.start!(kind: "crawl", scope: "wellcome", pid: Process.pid, started_by: "loop")
      cards.note!(live, note: "recovery wait 1/5: waiting 30m00s after 10 failed name lookups or connections")
      out, err, status = with_config(config) { run_cli(%w[runs]) }
      assert_nil status, err
      body = out.lines(chomp: true).drop(1)
      assert_match(/\A  running\s+crawl\s+wellcome/, body[0])
      assert_equal "      recovery wait 1/5: waiting 30m00s after 10 failed name lookups or connections", body[1]
    end
  end

  def test_runs_with_no_cards_says_so_and_creates_nothing
    with_cards_env do |config, cards|
      out, _err, status = with_config(config) { run_cli(%w[runs]) }
      assert_nil status
      assert_match(/no run cards/, out)
      refute File.exist?(cards.dir)
    end
  end

  def test_runs_show_prints_one_card_in_full_by_id_prefix
    with_cards_env do |config, cards|
      id = cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner",
                        price_seconds: 5400, price_note: "preflight: summed over 3 of 3 stages", log: "/l/r.log")

      out, err, status = with_config(config) { run_cli(["runs", "show", id[0, 24]]) }

      assert_nil status, err
      assert_match(/^id:\s+#{Regexp.escape(id)}$/, out)
      assert_match(/^state:\s+running \(recorded running\)$/, out)
      assert_match(/^price:\s+~1h30m.*preflight: summed over 3 of 3 stages/, out)
      assert_match(%r{^log:\s+/l/r\.log$}, out)
      assert_match(/^started by:\s+owner$/, out)
    end
  end

  def test_runs_show_refuses_an_unknown_id
    with_cards_env do |config, _cards|
      _out, err, status = with_config(config) { run_cli(%w[runs show nothing]) }
      assert_equal 1, status
      assert_match(/no run card matches "nothing"/, err)
    end
  end

  def test_runs_json_lists_every_card_with_its_read_state
    with_cards_env do |config, cards|
      cards.start!(kind: "crawl", scope: "ghost", pid: reaped_pid, started_by: "owner")
      id = cards.start!(kind: "crawl", scope: "wellcome", pid: Process.pid, started_by: "owner")

      out, err, status = with_config(config) { run_cli(%w[runs --json]) }
      assert_nil status, err
      body = JSON.parse(out)
      assert_equal cards.dir, body["dir"]
      assert_equal [id, true, "running"], body["runs"].first.values_at("id", "live", "state")
      assert_equal %w[died running], body["runs"].last.values_at("state", "recorded_state")

      out, = with_config(config) { run_cli(["runs", "show", id, "--json"]) }
      assert_equal id, JSON.parse(out)["id"]
    end
  end

  # -- the long-run control surface: start / stop, queued, card-less ---------

  # The detach is the suite's seam (never a real child): the spawner
  # records, the probe says the "child" lives.
  def with_control_seams(spawned, pricer: nil)
    original = Nabu::RunsCLI.control_seams
    alive = ->(pid) { [Process.pid, 777].include?(pid) }
    Nabu::RunsCLI.control_seams = {
      spawner: lambda { |script:, args:, log:|
        spawned << [script, args, log]
        777
      },
      alive: alive, sleeper: ->(_) {}, signal: ->(_sig, _pid) {}, **(pricer ? { pricer: pricer } : {})
    }
    yield
  ensure
    Nabu::RunsCLI.control_seams = original
  end

  # The ask rule's pricer, planted: every job priced +seconds+.
  class FixedPricer
    def initialize(seconds)
      @seconds = seconds
    end

    def price(kind:, scope:, passages: nil)
      Nabu::Ops::RunPricing::Price.new(seconds: @seconds, note: "planted price of #{kind} #{scope}",
                                       changes: { "documents" => 3, "passages" => passages || 300 })
    end

    def rates = Nabu::Ops::RunPricing::RateTable.from(nil, today: Date.new(2026, 12, 23))
  end

  # `runs price`: the price, the limit and whether a loop start would ask —
  # read-only, in words and as JSON.
  def test_runs_price_says_the_price_the_limit_and_whether_the_loop_would_ask
    with_cards_env do |config, cards|
      with_source(config)
      with_control_seams([], pricer: FixedPricer.new(2_400)) do
        out, err, status = with_config(config) { run_cli(%w[runs price load corpus --rates]) }
        assert_nil status, err
        lines = out.lines.map(&:chomp)
        assert_equal "load corpus: ~40m — planted price of load corpus", lines[0]
        assert_equal "changes: 3 documents · ~300 passages", lines[1]
        assert_equal "limit: 2h — 3× the estimate of 40m; the run is stopped cleanly there", lines[2]
        assert_equal "a loop start: runs without asking — priced 40m, over the 30m line, inside the phase allowance " \
                     "(40m of 1h)", lines[3]
        assert_match(/\Arate table of 2026-12-23: no sync of 100,000\+ indexed passages on record\z/, lines[4])

        out, err, status = with_config(config) { run_cli(%w[runs price load corpus --json]) }
        assert_nil status, err
        body = JSON.parse(out)
        assert_equal [2_400.0, 7_200, false, 1_800, 3_600], body.values_at("estimate_seconds", "limit_seconds", "asks",
                                                                           "ask_line_seconds", "phase_budget_seconds")
      end
      with_control_seams([], pricer: FixedPricer.new(4_000)) do
        out, = with_config(config) { run_cli(%w[runs price load corpus]) }
        assert_match(/^a loop start: ASKS — priced 1h06m\S*, over the 30m line and over the phase allowance /,
                     out)
      end
      with_control_seams([], pricer: FixedPricer.new(600)) do
        out, = with_config(config) { run_cli(%w[runs price load corpus]) }
        assert_match(/^a loop start: runs without asking — priced under the line \(~10m\)$/, out)
        assert_match(/^limit: 30m — 3× the estimate of 10m; the run is stopped cleanly there$/, out)
      end
      assert_empty cards.all, "pricing writes no card"
    end
  end

  def with_source(config, policy: "deferred")
    FileUtils.mkdir_p(File.dirname(config.sources_path))
    File.write(config.sources_path, "corpus:\n  adapter: TestAdapter\n  index_policy: #{policy}\n")
  end

  def with_env(name, value)
    original = ENV.fetch(name, nil)
    ENV[name] = value
    yield
  ensure
    ENV[name] = original
  end

  # The help describes the crawl's end-of-run load by today's rule: the
  # backlog decides (disk beyond the loaded), not what this run added.
  def test_runs_start_help_names_the_backlog_rule_for_the_crawls_load
    out, = run_cli(%w[runs help start])
    assert_match(/holds more of SLUG than\s+the library has loaded/, out)
    assert_match(/whatever this run added/, out)
    refute_match(/ends having added payloads/, out)
    assert_match(/loads between\s+slices/, out, "the periodic load is described")
  end

  def test_runs_start_load_detaches_the_load_and_lists_its_card
    with_cards_env do |config, cards|
      with_source(config)
      spawned = []
      with_control_seams(spawned) do
        out, err, status = with_config(config) { run_cli(%w[runs start load corpus]) }
        assert_nil status, err
        assert_match(/\Aload corpus started \(pid 777\) — sync --parse-only, then index refresh/, out)
        assert_match(/^price: unpriced — the ledger holds no load timing for corpus$/, out)
        assert_equal "corpus", spawned.first[1].first
        id = spawned.first[1].last
        assert_equal "owner", cards.find(id).started_by
      end
    end
  end

  def test_runs_start_refuses_the_loop_with_one_plain_line
    with_cards_env do |config, cards|
      with_source(config)
      spawned = []
      with_control_seams(spawned) do
        with_env("NABU_RUN_BY", "loop") do
          _out, err, status = with_config(config) { run_cli(%w[runs start load corpus]) }
          assert_equal 1, status
          assert_match(/\Aruns start refused — long runs are started by the owner; the loop starts one over the line /,
                       err)
          assert_match(/none is answered for load corpus .* — first load: no rate table — .*: to ask the owner, /,
                       err)
          assert_match(/with --what "what the job is" and --follows "what follows it by itself" and --hours N /, err)
        end
      end
      assert_empty spawned
      assert_empty cards.all
    end
  end

  def with_terminal(value)
    original = Nabu::Ops::RunCards.terminal_probe
    Nabu::Ops::RunCards.terminal_probe = -> { value }
    yield
  ensure
    Nabu::Ops::RunCards.terminal_probe = original
  end

  # The design end to end, with the "typed at a terminal?" probe injected:
  # without a terminal the start is the loop's and files a run request
  # named by its source; the owner answers at a terminal in two words (a
  # yes or no without one is refused); the loop then starts under it, and
  # the owner's no cancels it.
  def test_the_loop_asks_by_name_and_the_owner_answers_yes_or_no_at_a_terminal
    with_cards_env do |config, cards|
      with_source(config)
      spawned = []
      with_control_seams(spawned, pricer: FixedPricer.new(5_400)) do
        with_terminal(false) do
          _out, err, status = with_config(config) do
            run_cli(["runs", "start", "load", "corpus", "--what", "the crawl added 400 payloads", "--follows",
                     "nothing", "--hours", "2"])
          end
          assert_equal 1, status
          assert_match(/\Aruns start: not started — load corpus is over the line; filed run request corpus: estimate /,
                       err)
          assert_match(/; limit 2h elapsed — asked by the loop: under the 3× limit of 4h30m; priced 1h30m, over /,
                       err)
          assert_match(%r{; the owner answers at a terminal: bin/nabu yes corpus \(or bin/nabu no corpus\)$}, err)
          _out, err, status = with_config(config) { run_cli(%w[yes corpus]) }
          assert_equal 1, status
          assert_match(/\Ayes refused — only the owner answers — a command typed at a terminal/, err)
          _out, err, status = with_config(config) { run_cli(%w[no corpus]) }
          assert_equal 1, status
          assert_match(/\Ano refused — only the owner/, err)
        end
        assert_empty spawned

        with_terminal(true) do
          out, err, status = with_config(config) { run_cli(%w[requests]) }
          assert_nil status, err
          assert_match(/^Asked \(1\)$/, out)
          assert_match(/^corpus — the crawl added 400 payloads$/, out)

          # The yes acts: the load starts at once under the request.
          out, err, status = with_config(config) { run_cli(%w[yes 1 --hours 3]) }
          assert_nil status, err
          assert_match(/\A\(earlier number 1 is corpus\)\ncorpus: started \(pid 777\) — sync corpus --parse-only, /,
                       out)
          assert_match(/; estimate .*, limit 3h$/, out)
          assert_equal [Nabu::Ops::LongRuns::LOAD_SCRIPT, "owner"],
                       [spawned.first[0], cards.find(spawned.first[1][1]).started_by]
          assert_equal Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(config.local_dir)).find("corpus").id,
                       spawned.first[1][2]

          out, err, status = with_config(config) { run_cli(%w[no corpus]) }
          assert_nil status, err
          assert_equal "Cancelled corpus: nothing starts under it (a run waiting its turn is cancelled).\n", out
        end
      end
    end
  end

  # -- the older words: one release of aliases, each printing its new form ---

  def test_runs_approve_is_removed_and_the_other_older_words_print_their_new_form
    with_cards_env do |config, _cards|
      with_source(config)
      _out, err, status = with_config(config) do
        run_cli(["runs", "approve", "load", "corpus", "--hours", "2", "--words", "go"])
      end
      assert_equal 1, status
      assert_equal "runs approve: removed: start it yourself with bin/nabu runs start KIND SCOPE\n", err

      gateway = Nabu::Ops::RunApprovals.new(dir: Nabu::Ops::RunApprovals.dir(config.local_dir))
      RunRequestSeed.ask!(gateway, kind: "load", scope: "corpus")
      out, err, status = with_config(config) { run_cli(%w[runs requests]) }
      assert_nil status, err
      assert_match(%r{\A\(runs requests is now: bin/nabu requests\)\nRun requests\n}, out)
      out, = with_config(config) { run_cli(%w[runs approvals]) }
      assert_match(%r{\A\(runs approvals is now: bin/nabu requests\)\n}, out)

      with_terminal(false) do
        out, err, status = with_config(config) { run_cli(%w[runs release corpus]) }
        assert_nil status, err
        assert_equal "(runs release is now: bin/nabu requests withdraw NAME --reason \"...\")\n" \
                     "Withdrew corpus: nothing runs under it.\n", out
      end
      assert_equal "withdrawn", gateway.find("corpus").outcome

      RunRequestSeed.ask!(gateway, kind: "crawl", scope: "corpus")
      with_terminal(true) do
        out, err, status = with_config(config) { run_cli(%w[runs revoke crawl-corpus]) }
        assert_nil status, err
        assert_match(%r{\A\(runs revoke is now: bin/nabu no NAME\)\nRefused crawl-corpus: nothing runs}, out)
      end
    end
  end

  def test_runs_changed_reads_from_the_marker_and_marks_only_when_asked
    with_cards_env do |config, cards|
      live = cards.start!(kind: "crawl", scope: "wellcome", pid: Process.pid, started_by: "owner")
      out, err, status = with_config(config) { run_cli(%w[runs changed]) }
      assert_nil status, err
      assert_match(/\Aruns changed since no marker yet — every live or queued run: 1$/, out)
      assert_match(/^  RUNNING crawl of wellcome \[#{live}\] — pid #{Process.pid}/, out)
      assert_nil cards.read_mark, "a plain read stores nothing"

      out, = with_config(config) { run_cli(%w[runs changed --mark]) }
      assert_match(/^marked: the next `nabu runs changed` reads from now$/, out)
      out, = with_config(config) { run_cli(%w[runs changed]) }
      assert_match(/\Aruns changed since the marker of .*: 0$/, out)

      cards.finish!(live, state: "finished", exit_status: 0, result: "SUMMARY wellcome: cone end")
      out, = with_config(config) { run_cli(%w[runs changed --json]) }
      body = JSON.parse(out)
      assert_equal([[live, "finished"]], body["runs"].map { |run| run.values_at("id", "state") })

      out, err, status = with_config(config) { run_cli(%w[runs changed --since 2000-01-01T00:00:00Z]) }
      assert_nil status, err
      assert_match(/: 1$/, out.lines.first)
      _out, err, status = with_config(config) { run_cli(%w[runs changed --since nothing-like-it]) }
      assert_equal 1, status
      assert_match(/--since names neither a time nor a run card/, err)
    end
  end

  def test_queued_cards_list_in_their_own_group_start_by_id_and_cancel_by_stop
    with_cards_env do |config, cards|
      with_source(config)
      queued = cards.queue!(kind: "load", scope: "corpus", queued_by: "crawl run X: +2 held")
      cancel = cards.queue!(kind: "load", scope: "other", queued_by: "crawl run Y: +1 held")

      out, err, status = with_config(config) { run_cli(%w[runs]) }
      assert_nil status, err
      assert_match(/: 0 live, 2 queued, 0 ended$/, out)
      assert_match(/^  queued \(start: nabu runs start ID; cancel: nabu runs stop ID\):$/, out)
      assert_match(/^  queued\s+load\s+corpus\s+pid —\s+queued .* by crawl run X: \+2 held/, out)

      out, err, status = with_config(config) { run_cli(["runs", "stop", cancel]) }
      assert_nil status, err
      assert_match(/cancelled the queued load of other/, out)
      assert_equal "cancelled", cards.find(cancel).state

      spawned = []
      with_control_seams(spawned) do
        out, err, status = with_config(config) { run_cli(["runs", "start", queued]) }
        assert_nil status, err
        assert_match(/load corpus started \(pid 777\)/, out)
        assert_equal ["corpus", queued], spawned.first[1]
      end
    end
  end

  def test_runs_reconcile_closes_a_died_load_its_log_shows_complete
    with_cards_env do |config, cards|
      with_source(config, policy: "inline")
      log = cards.log_path("load-corpus")
      id = cards.start!(kind: "load", scope: "corpus", pid: reaped_pid, started_by: "owner", log: log)
      stamp = Time.now.utc.iso8601
      File.write(log, "#{stamp} STEP sync --parse-only: sync corpus --parse-only --accept-long\n  " \
                      "parse+load: corpus — 2 documents\n#{stamp} DONE sync --parse-only\n")

      out, err, status = with_config(config) { run_cli(["runs", "reconcile", id]) }
      assert_nil status, err
      assert_match(/reconciled #{id}: finished, exit 0 — load corpus done: sync --parse-only/, out)
      closed = cards.find(id)
      assert_equal %w[finished finished], [closed.state, closed.recorded_state]

      _out, err, status = with_config(config) { run_cli(["runs", "reconcile", id]) }
      assert_equal 1, status
      assert_match(/runs reconcile refused — run card #{id} reads finished/, err)
    end
  end

  def test_runs_start_refuses_a_card_that_is_not_queued
    with_cards_env do |config, cards|
      with_source(config)
      id = cards.start!(kind: "crawl", scope: "corpus", pid: Process.pid, started_by: "owner")
      _out, err, status = with_config(config) { run_cli(["runs", "start", id]) }
      assert_equal 1, status
      assert_match(/runs start refused — run card .* is running, not queued/, err)
    end
  end

  def test_runs_watch_once_prints_the_baseline_and_fails_only_on_a_run_that_needs_attention
    with_cards_env do |config, cards|
      live = cards.start!(kind: "crawl", scope: "wellcome", pid: Process.pid, started_by: "owner")
      out, err, status = with_config(config) { run_cli(%w[runs watch --once]) }
      assert_nil status, err
      assert_match(/\A\S+Z RUNNING crawl of wellcome \[#{live}\] — pid #{Process.pid} \(unpriced\)$/, out)

      dead = cards.start!(kind: "load", scope: "ghost", pid: reaped_pid, started_by: "owner")
      out, err, status = with_config(config) { run_cli(%w[runs watch --once]) }
      assert_equal 1, status
      refute_match(/ghost/, out, "a died card is not baseline (not live); the exit says it")
      assert_match(/runs watch: 1 run\(s\) need attention — load of ghost reads died/, err)

      with_config(config) { run_cli(["runs", "stop", dead]) }
      _out, err, status = with_config(config) { run_cli(%w[runs watch --once]) }
      assert_nil status, err
    end
  end

  # A trickle started before run cards (a pidfile, no card) is named and
  # never errors the listing.
  def test_a_cardless_trickle_is_listed_on_its_own_line
    with_cards_env do |config, _cards|
      dir = File.join(config.local_dir, "trickle")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "wellcome.pid"), "#{Process.pid}\n")
      File.write(File.join(dir, "wellcome.log"), "t1 START wellcome/zips\n")

      out, err, status = with_config(config) { run_cli(%w[runs]) }
      assert_nil status, err
      assert_match(/^  running\s+crawl\s+wellcome\s+pid #{Process.pid}\s+no run card \(started before run cards\) — /,
                   out)
      assert_match(/— stop: bundle exec rake "trickle:stop\[wellcome\]"$/, out)
      out, = with_config(config) { run_cli(%w[runs --json]) }
      assert_equal [{ "scope" => "wellcome", "pid" => Process.pid }], JSON.parse(out)["cardless_trickles"]
    end
  end

  # -- the roster: `nabu runs roster [SLUG]` -----------------------------------

  # A paced-crawl adapter (its lane never asked anything: the roster reads
  # declarations, ledgers and state files only).
  class RosterAdapter
    LANE = Nabu::PacedCrawl::Spec.new(
      name: "pages", ledger_file: ".pages.json", classes: { denied: "denied" }, delay: 1, slice: 5,
      schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase, slices_per_phase: 3, stop_after_zero_slices: 3)
    )

    def paced_crawls(workdir, progress: nil)
      { "pages" => Nabu::PacedCrawl::Engine.new(spec: LANE, dir: workdir, progress: progress,
                                                universe: -> { raise "no scan" }, held: ->(_) { raise "no scan" },
                                                fetch_one: ->(_) { raise "no network" }) }
    end
  end

  def with_roster_sources(config)
    FileUtils.mkdir_p(File.dirname(config.sources_path))
    File.write(config.sources_path, "quiet:\n  adapter: #{RosterAdapter.name}\n" \
                                    "busy:\n  adapter: #{RosterAdapter.name}\n" \
                                    "plain:\n  adapter: TestAdapter\n")
  end

  # `runs price crawl SLUG`: a priced paced crawl — however long — is a
  # loop start that runs without asking, held to 3× its price; an
  # unpriced one still asks, and the tool writes what and follows.
  def test_runs_price_of_a_paced_crawl_says_a_loop_start_runs_without_asking
    with_cards_env do |config, cards|
      with_roster_sources(config)
      with_control_seams([], pricer: FixedPricer.new(18_000)) do
        out, err, status = with_config(config) { run_cli(%w[runs price crawl quiet]) }
        assert_nil status, err
        lines = out.lines(chomp: true)
        assert_equal "limit: 15h — 3× the estimate of 5h; the run is stopped cleanly there", lines[2]
        assert_equal "a loop start: runs without asking — a paced crawl priced 5h is the loop's to start inside an " \
                     "adopted phase, held to 3× its price and resumed by its next slice; it does not draw on the " \
                     "phase allowance (it only fetches; the overlap table admits it beside other work)", lines[3]
      end
      unpriced = Class.new(FixedPricer) do
        def price(kind:, scope:, passages: nil) # rubocop:disable Lint/UnusedMethodArgument
          Nabu::Ops::RunPricing::Price.new(seconds: nil, note: "crawl: no lane's remaining is on record")
        end
      end
      with_control_seams([], pricer: unpriced.new(0)) do
        out, = with_config(config) { run_cli(%w[runs price crawl quiet]) }
        assert_match(/^a loop start: ASKS — crawl: no lane's remaining is on record \(it files a run request; --hours/,
                     out)
        assert_match(/the tool writes what the job is and what follows it\)$/, out)
      end
      assert_empty cards.all
    end
  end

  def test_runs_roster_lists_every_paced_source_live_first_with_its_command
    with_cards_env do |config, cards|
      with_roster_sources(config)
      dir = File.join(config.local_dir, "trickle")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, "busy.pid"), "777\n")
      File.write(File.join(dir, "busy.log"), "2026-12-06T09:00:00Z START busy/pages (pid 777): held 3, remaining 9\n")
      id = cards.start!(kind: "crawl", scope: "busy", pid: 777, started_by: "owner")

      out, err, status = with_control_seams([]) { with_config(config) { run_cli(%w[runs roster]) } }

      assert_nil status, err
      lines = out.lines(chomp: true)
      assert_equal "paced crawls: 2 declared — 1 running, 1 never run", lines[0]
      assert_match(/\A  source +state +held +remaining +unloaded +approval +last event\z/, lines[1])
      assert_match(/\A  busy +running +3 +9 +3 +none +2026-12-06 start\z/, lines[2])
      assert_match(/\A  quiet +never run +\? +\? +— +none +—\z/, lines[3])
      assert_match(%r{\Adetail: bin/nabu runs roster --detail }, lines.last)
      assert(lines.all? { |text| text.length <= 100 }, "cut to 100 columns off a terminal")
      refute_match(/plain/, out)

      out, err, status = with_control_seams([]) { with_config(config) { run_cli(%w[runs roster --detail]) } }

      assert_nil status, err
      lines = out.lines(chomp: true)
      assert_equal "paced crawls: 2 declared — 1 running, 1 never run", lines[0]
      assert_match(/\A  busy +running \(pid 777\) +held 3, remaining 9 \(as logged\) · unloaded 3 +approval: none\z/,
                   lines[1])
      assert_match(%r{\A      stop: bin/nabu runs stop #{id} · last 2026-12-06 09:00 UTC: START busy}, lines[2])
      assert_match(/\A  quiet +never run /, lines[3])
      assert_match(%r{\A      start: bin/nabu runs start crawl quiet · never run on this box}, lines[4])
      refute_match(/plain/, out)
    end
  end

  # The roster reads the box's run ledger for the last load: a source
  # crawled since (here never loaded) shows its backlog and the load to
  # start, in text and JSON.
  def test_runs_roster_shows_the_unloaded_backlog_and_the_load_to_start
    with_cards_env do |config, _cards|
      with_roster_sources(config)
      Nabu::Store::Ledger.open!(config.history_path).disconnect
      dir = File.join(config.canonical_dir, "quiet")
      FileUtils.mkdir_p(dir)
      File.write(File.join(dir, ".pages.json"),
                 JSON.generate("denied" => [], "last_slice" => { "at" => "2026-12-06T09:00:00Z",
                                                                 "classification" => "yield",
                                                                 "held" => { "before" => 0, "after" => 4 },
                                                                 "remaining" => { "before" => 9, "after" => 5 } }))

      out, err, status = with_control_seams([]) { with_config(config) { run_cli(%w[runs roster]) } }
      assert_nil status, err
      assert_match(/^  quiet +idle +4 +5 +4 +none +2026-12-06 yield$/, out)

      out, err, status = with_control_seams([]) { with_config(config) { run_cli(%w[runs roster --detail]) } }
      assert_nil status, err
      assert_match(/^  quiet +idle +held 4, remaining 5 · unloaded 4 /, out)
      assert_match(%r{^      start: bin/nabu runs start crawl quiet · load: bin/nabu runs start load quiet}, out)

      out, = with_config(config) { run_cli(%w[runs roster quiet --json]) }
      row = JSON.parse(out)
      assert_equal [4, true, nil, "bin/nabu runs start load quiet"],
                   row.values_at("unloaded", "unloaded_exact", "last_load_at", "load_command")
    end
  end

  # A registered source that paces its own fetch outside the paced-crawl
  # declaration is no row the runner can run, but it is a known paced
  # long run: it closes the roster in a block of its own, with its reason
  # and the command that reads it.
  def test_runs_roster_names_the_paced_sources_not_runnable_here
    with_cards_env do |config, _cards|
      with_roster_sources(config)
      File.write(config.sources_path, "nb-no:\n  adapter: TestAdapter\n", mode: "a")

      out, err, status = with_control_seams([]) { with_config(config) { run_cli(%w[runs roster]) } }
      assert_nil status, err
      assert_match(%r{^paced, not runnable here — each paces its own fetch, read by `bin/nabu sync SLUG`:$}, out)
      assert_match(/^  nb-no +#{Regexp.escape(Nabu::Ops::RunRoster::OFF_RAIL.fetch('nb-no'))}$/, out)
      refute_match(/^  lotsawa-house /, out, "only registered sources are named")

      detail, = with_control_seams([]) { with_config(config) { run_cli(%w[runs roster --detail]) } }
      assert_match(/^  nb-no +/, detail)

      _out, err, status = with_config(config) { run_cli(%w[runs roster nb-no]) }
      assert_equal 1, status
      assert_match(%r{nb-no paces its own fetch, off the paced-crawl runner: .* — read it with `bin/nabu sync nb-no`},
                   err)
    end
  end

  def test_runs_roster_json_and_one_slug_in_full
    with_cards_env do |config, _cards|
      with_roster_sources(config)
      out, err, status = with_config(config) { run_cli(%w[runs roster --json]) }
      assert_nil status, err
      rows = JSON.parse(out)
      assert_equal(%w[busy quiet], rows.map { |row| row["slug"] })
      assert_equal(%w[never-run never-run], rows.map { |row| row["state"] })
      assert_equal "bin/nabu runs start crawl quiet", rows.last["start_command"]
      assert_nil rows.last["approval"]

      out, = with_config(config) { run_cli(%w[runs roster quiet]) }
      assert_match(/^source: +quiet$/, out)
      assert_match(/^lane pages: +no slice recorded$/, out)
      assert_match(%r{^start: +bin/nabu runs start crawl quiet$}, out)

      out, = with_config(config) { run_cli(%w[runs roster quiet --json]) }
      assert_equal "quiet", JSON.parse(out)["slug"]

      _out, err, status = with_config(config) { run_cli(%w[runs roster plain]) }
      refute_nil status
      assert_match(/plain is no paced-crawl source \(the roster: busy, quiet\)/, err)
    end
  end

  # -- the block review: `nabu runs blocks [SLUG]` ---------------------------

  # A paced lane over p1..p6 (the review reads the census, never held? or
  # upstream).
  class BlocksAdapter
    LANE = RosterAdapter::LANE

    def paced_crawls(workdir, progress: nil)
      { "pages" => Nabu::PacedCrawl::Engine.new(spec: LANE, dir: workdir, progress: progress,
                                                universe: -> { %w[p1 p2 p3 p4 p5 p6] },
                                                held: ->(_) { raise "no scan" },
                                                fetch_one: ->(_) { raise "no network" }) }
    end
  end

  def test_runs_blocks_lists_a_proven_past_block_and_writes_nothing
    Dir.mktmpdir("nabu-runs-blocks") do |root|
      config = runs_config(root)
      FileUtils.mkdir_p(File.dirname(config.sources_path))
      File.write(config.sources_path, "walled:\n  adapter: #{BlocksAdapter.name}\n" \
                                      "plain:\n  adapter: TestAdapter\n")
      out, err, status = with_config(config) { run_cli(%w[runs blocks]) }
      assert_nil status, err
      assert_match(/\Ano past slice on this box is proven a whole-site block — nothing to hand back$/, out)

      ledger = File.join(config.canonical_dir, "walled", ".pages.json")
      FileUtils.mkdir_p(File.dirname(ledger))
      slice = { "at" => "2026-12-07T21:05:00Z", "classification" => "upstream_refusing", "ok" => 0,
                "attempted" => 2, "refused" => { "denied" => 2 }, "frontier" => { "before" => "p2", "after" => "p4" },
                "reprobe" => { "id" => "p1", "status" => "denied", "http_status" => 403 } }
      File.write(ledger, JSON.generate("denied" => %w[p2 p3], "last_slice" => slice))
      before = File.read(ledger)

      out, = with_config(config) { run_cli(%w[runs blocks]) }
      assert_match(/\A1 past slice\(s\) proven a whole-site block, 0 unproven/, out)
      assert_match(%r{^walled/pages 2026-12-07T21:05:00Z \(crawl ledger's last slice\): 2 asked}, out)
      assert_match(/still ledgered in p2 → p4: 2 — denied 2 \(p2…p3\)$/, out)
      assert_equal before, File.read(ledger), "the review only reads"

      out, = with_config(config) { run_cli(%w[runs blocks walled --json]) }
      assert_equal([{ "denied" => %w[p2 p3] }], JSON.parse(out).map { |row| row["ledgered"] })

      _out, err, status = with_config(config) { run_cli(%w[runs blocks plain]) }
      refute_nil status
      assert_match(/plain is no paced-crawl source/, err)
    end
  end

  # -- `nabu runs others`: the look for other library processes ------------

  OTHERS_PS = <<~PS
    17929 ttys003  Sun Dec 27 20:22:28 2026     ruby bin/nabu sync --all
    44734 ??       Mon Dec 28 03:53:08 2026     ruby bin/nabu search Gallia
    50005 ttys004  Mon Dec 28 04:03:00 2026     ruby /Users/x/.gem/bin/rake builders:century_terms
  PS

  # The listing stubbed, and every pid in it alive to the run cards.
  def with_ps(text)
    original = Nabu::RunsCLI.instance_variable_get(:@ps_seam)
    seams = Nabu::RunsCLI.control_seams
    Nabu::RunsCLI.ps_seam = -> { text }
    Nabu::RunsCLI.control_seams = seams.merge(alive: ->(_) { true })
    yield
  ensure
    Nabu::RunsCLI.ps_seam = original
    Nabu::RunsCLI.control_seams = seams
  end

  def test_runs_others_lists_every_other_library_process_and_exits_three
    Dir.mktmpdir("nabu-runs-others") do |root|
      config = runs_config(root)
      cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir), alive: ->(_) { true })
      card = cards.start!(kind: "sync", scope: "corpus", pid: 17_929, started_by: "owner")
      out, _err, status = with_ps(OTHERS_PS) { with_config(config) { run_cli(%w[runs others]) } }
      assert_equal 3, status, "a script stops on it"
      assert_match(/\Aother library processes on this box: 2$/, out)
      assert_match(%r{^  pid 17929  since \d{4}-\d\d-\d\d \d\d:\d\d UTC  ttys003  nabu sync — ruby bin/nabu sync },
                   out)
      assert_match(/ --all  \(run card #{card}\)$/, out, "the register's card for that pid is named")
      assert_match(%r{^  pid 50005  .*  ttys004  rake builders — ruby /Users/x/\.gem/bin/rake builders:century_terms$},
                   out)
      refute_match(/search/, out, "a reader holds no write")
      json, = with_ps(OTHERS_PS) { with_config(config) { run_cli(%w[runs others --json]) } }
      assert_equal([[17_929, "ttys003", "nabu sync"], [50_005, "ttys004", "rake builders"]],
                   JSON.parse(json).map { |row| row.values_at("pid", "tty", "what") })
    end
  end

  def test_runs_others_with_none_running_says_so_and_exits_zero
    Dir.mktmpdir("nabu-runs-others") do |root|
      out, _err, status = with_ps("44734 ??  Mon Dec 28 03:53:08 2026  ruby bin/nabu search x\n") do
        with_config(runs_config(root)) { run_cli(%w[runs others]) }
      end
      assert_nil status
      assert_equal "no other library process runs on this box\n", out
    end
  end

  private

  # A pid no process holds (a reaped child's).
  def reaped_pid
    pid = Process.spawn(RbConfig.ruby, "-e", "exit 0")
    Process.wait(pid)
    pid
  end

  def seed(ledger)
    now = Time.now
    ledger[:runs].insert(source_slug: "dead", kind: "sync", started_at: now - STALE - 60, status: "running")
    ledger[:runs].insert(source_slug: "older", kind: "rebuild", started_at: now - STALE - 86_400,
                         loaded_at: now - STALE - 80_000, status: "running")
    ledger[:runs].insert(source_slug: "live", kind: "sync", started_at: now - 3_600, status: "running")
    ledger[:runs].insert(source_slug: "done", kind: "sync", started_at: now - STALE - 60,
                         finished_at: now - STALE, status: "succeeded")
  end

  def runs_config(root)
    Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                     local_dir: File.join(root, "local"), sources_path: File.join(root, "config", "sources.yml"),
                     config_path: File.join(root, "config", "nabu.yml"))
  end

  def with_runs_env
    Dir.mktmpdir("nabu-runs-cli") do |root|
      config = runs_config(root)
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      yield config, ledger
    ensure
      ledger&.disconnect
    end
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      exc = begin
        Nabu::CLI.start(argv)
        nil
      rescue SystemExit => e
        e
      end
      status = exc&.status
    end
    [out, err, status]
  end
end
