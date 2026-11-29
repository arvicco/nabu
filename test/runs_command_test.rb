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
  def with_control_seams(spawned)
    original = Nabu::RunsCLI.control_seams
    alive = ->(pid) { [Process.pid, 777].include?(pid) }
    Nabu::RunsCLI.control_seams = {
      spawner: lambda { |script:, args:, log:|
        spawned << [script, args, log]
        777
      },
      alive: alive, sleeper: ->(_) {}, signal: ->(_sig, _pid) {}
    }
    yield
  ensure
    Nabu::RunsCLI.control_seams = original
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
          assert_equal "runs start refused — long runs are started by the owner\n", err
        end
      end
      assert_empty spawned
      assert_empty cards.all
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
