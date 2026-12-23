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
          assert_match(/\Aruns start refused — long runs are started by the owner; the loop starts one only under /,
                       err)
          assert_match(/none is in force for load corpus .* — to ask the owner, repeat the start with --why/, err)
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
  # without a terminal the start is the loop's and files a numbered
  # request; the owner answers at a terminal in two words (a yes or no
  # without one is refused); the loop then starts under it, hands it back,
  # and the one list shows the three headings.
  def test_the_loop_asks_by_number_and_the_owner_answers_yes_or_no_at_a_terminal
    with_cards_env do |config, cards|
      with_source(config)
      spawned = []
      with_control_seams(spawned) do
        with_terminal(false) do
          _out, err, status = with_config(config) do
            run_cli(["runs", "start", "load", "corpus", "--why", "the crawl added 400 payloads", "--hours", "2"])
          end
          assert_equal 1, status
          assert_match(/\Aruns start: not started — no approval in force for load corpus; filed request 1: up to /,
                       err)
          assert_match(%r{; the owner answers at a terminal: bin/nabu yes 1 \(or bin/nabu no 1\)$}, err)
          _out, err, status = with_config(config) { run_cli(%w[yes 1]) }
          assert_equal 1, status
          assert_match(/\Ayes refused — only the owner answers, approves or revokes — a command typed at a terminal/,
                       err)
          _out, err, status = with_config(config) { run_cli(%w[no 1]) }
          assert_equal 1, status
          assert_match(/\Ano refused — only the owner/, err)
          _out, err, status = with_config(config) { run_cli(%w[runs requests --mark]) }
          assert_equal 1, status
          assert_match(/--mark refused — the marker is the owner's look/, err)
        end
        assert_empty spawned

        with_terminal(true) do
          out, err, status = with_config(config) { run_cli(%w[runs requests]) }
          assert_nil status, err
          assert_match(/^waiting for the owner's answer: 1$/, out)
          assert_match(/^  1  load corpus — asks up to 2h elapsed; price unpriced/, out)
          assert_match(/^      asked by the loop \(no terminal\) \d{4}-\d\d-\d\d: "the crawl added 400 payloads"$/, out)

          out, err, status = with_config(config) { run_cli(%w[yes 1 --hours 3]) }
          assert_nil status, err
          assert_equal "Approved request 1: the loop may run load corpus for up to 3h elapsed.\n", out
        end

        with_terminal(false) do
          out, err, status = with_config(config) { run_cli(%w[runs start load corpus]) }
          assert_nil status, err
          assert_match(/^under approval .*: up to 3h elapsed in all$/, out)
          card = cards.find(spawned.first[1][1])
          assert_equal "loop", card.started_by

          out, err, status = with_config(config) { run_cli(%w[runs release 1]) }
          assert_nil status, err
          assert_match(/\AHanded back approval 1: the loop may no longer start load corpus under it/, out)
        end

        with_terminal(true) do
          out, = with_config(config) { run_cli(%w[runs requests]) }
          assert_match(/^in force: none$/, out)
          assert_match(/^closed since the owner last looked \(no marker yet — every closed one\): 1$/, out)
          assert_match(/^  1  load corpus — closed \d{4}-\d\d-\d\d: handed back by the loop \(runs release 1\)$/, out)
          out, err, status = with_config(config) { run_cli(%w[runs requests --mark]) }
          assert_nil status, err
          assert_match(/^marked: "closed since the owner last looked" reads from now$/, out)

          with_terminal(false) do
            with_config(config) { run_cli(["runs", "start", "load", "corpus", "--why", "more", "--hours", "1"]) }
          end
          out, = with_config(config) { run_cli(%w[no 2]) }
          assert_equal "Refused request 2: the loop may not run load corpus.\n", out
        end
      end
    end
  end

  # -- run approvals: approve / approvals / revoke, and the loop's start -----

  def test_the_owner_approves_the_loop_starts_under_it_and_cannot_approve_itself
    with_cards_env do |config, cards|
      with_source(config)
      words = "Load corpus when it has fetched; two hours at most."
      with_env("NABU_RUN_BY", "loop") do
        _out, err, status = with_config(config) do
          run_cli(["runs", "approve", "load", "corpus", "--hours", "2", "--words", words])
        end
        assert_equal 1, status
        assert_equal "runs approve refused — #{Nabu::Ops::RunApprovals::OWNER_ONLY}\n", err
      end

      out, err, status = with_config(config) do
        run_cli(["runs", "approve", "load", "corpus", "--hours", "2", "--words", words])
      end
      assert_nil status, err
      id = out[/\(([^)]+)\): up to/, 1]
      assert_match(/\Aapproved load corpus \(#{id}\): up to 2h elapsed — approval 1$/, out)
      assert File.file?(File.join(config.local_dir, "config", "run_approvals", "#{id}.yml"))

      out, err, status = with_config(config) { run_cli(%w[runs approvals]) }
      assert_nil status, err
      assert_match(/: 0 waiting, 1 in force, 0 refused, 0 closed$/, out)
      assert_match(/^  1  #{id}  load corpus  in force — approved \d{4}-\d{2}-\d{2}$/, out)
      assert_match(/^    used: 0s elapsed; left: 2h elapsed$/, out)
      assert_match(/^    words: #{Regexp.escape(words.inspect)}$/, out)

      spawned = []
      with_control_seams(spawned) do
        with_env("NABU_RUN_BY", "loop") do
          out, err, status = with_config(config) { run_cli(%w[runs start load corpus]) }
          assert_nil status, err
          assert_match(/^under approval #{id}: up to 2h elapsed in all$/, out)
        end
      end
      card = cards.find(spawned.first[1][1])
      assert_equal ["loop", id], [card.started_by, card.approval]
      out, = with_config(config) { run_cli(["runs", "show", card.id]) }
      assert_match(/^approval:\s+#{id}$/, out)

      with_env("NABU_RUN_BY", "loop") do
        _out, err, status = with_config(config) { run_cli(["runs", "revoke", id]) }
        assert_equal 1, status
        assert_match(/runs revoke refused — only the owner answers, approves or revokes/, err)
      end
      out, err, status = with_config(config) { run_cli(["runs", "revoke", id[0, 12]]) }
      assert_nil status, err
      assert_match(/\Arevoked #{id} \(load corpus\) — the loop may no longer start it/, out)
    end
  end

  # The carry-over report: an approval written in the first format is
  # listed with its number, and the report names what the closing rule
  # would close (here: its spent limit) without closing anything.
  def test_requests_closable_reports_the_carried_over_approvals_the_rule_would_close_and_closes_none
    with_cards_env do |config, _cards|
      with_source(config)
      dir = Nabu::Ops::RunApprovals.dir(config.local_dir)
      FileUtils.mkdir_p(dir)
      path = File.join(dir, "20261201-load-corpus.yml")
      File.write(path, YAML.dump("id" => "20261201-load-corpus", "kind" => "load", "scope" => "corpus",
                                 "limits" => { "hours" => 1.0 }, "words" => "load it", "approved_at" =>
                                 "2026-12-01T09:00:00Z", "revoked_at" => nil, "whole" => nil, "format" => 1,
                                 "runs" => [{ "id" => "r1", "pid" => nil, "started_at" => "2026-12-01T09:00:00Z",
                                              "spent_seconds" => 3600.0, "ended_at" => "2026-12-01T10:00:00Z",
                                              "ending" => "stopped" }]))
      before = File.read(path)
      out, err, status = with_config(config) { run_cli(%w[runs requests --closable]) }
      assert_nil status, err
      assert_match(/\Athe closing rule would close 1 of 1 approval\(s\) in force — this report closes nothing:$/, out)
      assert_match(/^  1  load corpus \(carried over, approved 2026-12-01\) — its hours limit is spent$/, out)
      assert_equal before, File.read(path), "nothing is written"

      out, = with_config(config) { run_cli(%w[runs requests]) }
      assert_match(/^  1  load corpus — up to 1h elapsed; used 1h elapsed, left 0s elapsed$/, out)
      assert_match(/^      approved by the owner \(terminal not recorded\) 2026-12-01 — carried over from the first /,
                   out)
    end
  end

  def test_approve_refuses_a_limit_the_kind_cannot_meter_or_a_share_without_its_whole
    with_cards_env do |config, _cards|
      with_source(config)
      _out, err, status = with_config(config) do
        run_cli(["runs", "approve", "load", "corpus", "--passages", "10", "--words", "x"])
      end
      assert_equal 1, status
      assert_equal "runs approve refused — a load run meters hours only — no passages limit\n", err
      _out, err, status = with_config(config) do
        run_cli(["runs", "approve", "embed", "corpus", "--of", "unembedded", "--words", "x"])
      end
      assert_equal 1, status
      assert_equal "runs approve refused — --of names the whole of a --share\n", err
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
