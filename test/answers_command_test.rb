# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "yaml"

# `nabu yes NAME` / `nabu no NAME` — the owner's answers, and the yes that
# acts: the job starts within the call under its card (architecture §20,
# "Who starts"). The detach is the suite's seam (RunsCLI.control_seams):
# the spawner records and takes the child's first acts in-process; the
# "typed at a terminal?" probe is injected (RunCards.terminal_probe).
class AnswersCommandTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  L = Nabu::Ops::LongRuns

  def setup
    @root = Dir.mktmpdir("nabu-answers-cli")
    @config = Nabu::Config.new(canonical_dir: File.join(@root, "canonical"), db_dir: File.join(@root, "db"),
                               local_dir: File.join(@root, "local"),
                               sources_path: File.join(@root, "config", "sources.yml"),
                               config_path: File.join(@root, "config", "nabu.yml"))
    @register = File.join(@root, "run-requests.md")
    FileUtils.mkdir_p(File.join(@config.local_dir, "config"))
    File.write(Nabu::Config.local_settings_path(@config.local_dir),
               YAML.dump("boards" => { "run_requests" => @register }))
    FileUtils.mkdir_p(File.dirname(@config.sources_path))
    File.write(@config.sources_path, "skvr:\n  adapter: TestAdapter\n  index_policy: inline\n" \
                                     "erab:\n  adapter: TestAdapter\n  index_policy: inline\n" \
                                     "vnsk:\n  adapter: TestAdapter\n  index_policy: inline\n")
    @spawned = []
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def gateway = A.new(dir: A.dir(@config.local_dir))
  def cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@config.local_dir))

  def ask(scope, **fields) = RunRequestSeed.ask!(gateway, kind: "load", scope: scope, **fields)

  # The spawner records and, when the child would not wait, takes its
  # first acts in-process (its card adopted, its Guard begun) — what the
  # real child does within a second of its spawn.
  def with_seams
    original = Nabu::RunsCLI.control_seams
    Nabu::RunsCLI.control_seams = {
      spawner: lambda { |script:, args:, log:|
        @spawned << [script, args, log]
        if script == L::LOAD_SCRIPT && !args.include?(L::WAIT_FLAG)
          item = L::ChainItem.new(kind: "load", scope: args[0], card_id: args[1], approval_id: args[2])
          L.begin_child(@config, item, pid: 777)
        end
        777
      },
      alive: ->(pid) { [Process.pid, 777].include?(pid) }, sleeper: ->(_) {}, signal: ->(_sig, _pid) {}
    }
    yield
  ensure
    Nabu::RunsCLI.control_seams = original
  end

  def with_terminal(value)
    original = Nabu::Ops::RunCards.terminal_probe
    Nabu::Ops::RunCards.terminal_probe = -> { value }
    yield
  ensure
    Nabu::Ops::RunCards.terminal_probe = original
  end

  # The acceptance scenario: the owner answers yes and the load is running
  # within the call — the card asked → answered → running, the spawner
  # given the load script, the scope and the card, the register Running.
  def test_the_owner_answers_yes_and_the_load_is_running_within_the_call
    request = ask("skvr", estimate_seconds: 1980.0)
    assert_equal "asked", request.state
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    out, err, status = with_seams { run_cli(%w[yes skvr]) }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_nil status, err
    script, args, log = @spawned.first
    assert_equal L::LOAD_SCRIPT, script
    assert_equal ["skvr", args[1], request.id], args
    run = cards.find(args[1])
    assert_equal [request.id, "owner"], [run.approval, run.started_by]
    after = gateway.find("skvr")
    assert_equal ["running", "yes", "owner", true, "yes skvr"],
                 [after.state, after.answer.verb, after.answer.by, after.answer.terminal, after.answer.words]
    assert_match(/^## Running \(1\)$/, File.read(@register))
    assert_operator elapsed, :<, 1.0
    assert_equal "skvr: started (pid 777) — sync skvr --parse-only; estimate ~33m, limit 2h\n" \
                 "log: #{log}\n" \
                 "the alarm rings when it ends; the outcome is written on the register (stop: bin/nabu no skvr)\n",
                 out
  end

  def test_an_earlier_number_resolves_and_the_name_is_printed_back
    request = ask("skvr")
    out, err, status = with_seams { run_cli(["yes", request.number.to_s, "--hours", "3"]) }
    assert_nil status, err
    assert_match(/\A\(earlier number #{request.number} is skvr\)\nskvr: started \(pid 777\) — .*, limit 3h$/, out)
    assert_equal 3 * 3600.0, gateway.find("skvr").answer.limit_given
  end

  def test_beside_a_live_writer_the_answer_is_queued_behind_it
    cards.start!(kind: "load", scope: "erab", pid: Process.pid, started_by: "loop")
    ask("skvr")
    out, err, status = with_seams { run_cli(%w[yes skvr]) }
    assert_nil status, err
    assert_equal "skvr: answered yes — queued behind load erab (pid #{Process.pid}); it starts by itself when " \
                 "that ends (its limit is not spent while it waits)", out.lines(chomp: true).first
    assert_equal L::WAIT_FLAG, @spawned.first[1].last
    assert_equal "answered", gateway.find("skvr").state
    assert_match(/^## Answered \(1\)$/, File.read(@register))
  end

  def test_no_refuses_an_asked_request_and_cancels_a_running_one
    ask("erab", queue_row: "row-12")
    out, err, status = with_seams { run_cli(%w[no erab]) }
    assert_nil status, err
    assert_equal "Refused erab: nothing runs; the source stays fetched and unloaded, on queue row row-12.\n", out
    assert_equal "refused", gateway.find("erab").outcome

    ask("skvr")
    with_seams { run_cli(%w[yes skvr]) }
    out, err, status = with_seams { run_cli(["no", "skvr", "--words", "stop it"]) }
    assert_nil status, err
    assert_equal "Cancelled skvr: a live run under it stops at its next progress check.\n", out
    ended = YAML.safe_load_file(gateway.find("skvr").path)
    assert_equal ["cancelled", "stop it"], [ended["outcome"], ended.dig("answer", "cancelled", "words")]
    assert_match(/^## Ended \(2\)/, File.read(@register))
  end

  def test_no_on_an_answered_request_waiting_its_turn_cancels_it
    cards.start!(kind: "load", scope: "erab", pid: Process.pid, started_by: "loop")
    ask("skvr")
    with_seams { run_cli(%w[yes skvr]) }
    out, err, status = with_seams { run_cli(%w[no skvr]) }
    assert_nil status, err
    assert_equal "Cancelled skvr: nothing starts under it (a run waiting its turn is cancelled).\n", out
  end

  # yes and no stay the owner's: without a terminal (or with
  # NABU_RUN_BY=loop at one) they are refused with one plain sentence,
  # before anything is read or written.
  def test_the_loop_is_refused_without_a_terminal
    ask("skvr")
    with_seams do
      with_terminal(false) do
        _out, err, status = run_cli(%w[yes skvr])
        assert_equal 1, status
        assert_equal "yes refused — #{A::OWNER_ONLY}\n", err
        _out, err, status = run_cli(%w[no skvr])
        assert_equal 1, status
        assert_equal "no refused — #{A::OWNER_ONLY}\n", err
      end
      with_terminal(true) do
        with_env("NABU_RUN_BY", "loop") do
          _out, err, status = run_cli(%w[yes skvr])
          assert_equal 1, status
          assert_match(/\Ayes refused — only the owner answers/, err)
        end
      end
    end
    assert_empty @spawned
    assert_equal "asked", gateway.find("skvr").state
  end

  # A basket answered whole runs its items in series in ONE chain child;
  # --except leaves an item asked.
  def test_a_basket_answered_whole_starts_one_chain_and_except_leaves_an_item_asked
    %w[skvr erab vnsk].each { |scope| ask(scope, basket: "first-loads-2026-12-23", estimate_seconds: 600.0) }
    out, err, status = with_seams { run_cli(%w[yes first-loads-2026-12-23 --except erab]) }
    assert_nil status, err
    assert_equal 1, @spawned.size
    script, args, = @spawned.first
    assert_equal L::CHAIN_SCRIPT, script
    assert_equal(%w[skvr vnsk], args.each_slice(4).map { |item| item[1] })
    assert_match(/\Abasket first-loads-2026-12-23: started \(pid 777\) — 2 item\(s\) in series: skvr, vnsk; /, out)
    assert_equal(%w[answered asked answered], %w[skvr erab vnsk].map { |name| gateway.find(name).state })
  end

  # A request whose run died stays running and restartable: yes starts it
  # again under the same card, the died run charged.
  def test_yes_restarts_a_request_whose_run_died
    request = ask("skvr")
    gateway.answer_yes!("skvr", started_by: "owner", terminal: true)
    gateway.begin_run!("skvr", run_id: "r0", pid: reaped_pid)
    out, err, status = with_seams { run_cli(%w[yes skvr]) }
    assert_nil status, err
    assert_match(/\Askvr: started \(pid 777\)/, out)
    assert_equal([%w[died r0], [nil, @spawned.first[1][1]]],
                 gateway.find(request.id).runs.map { |entry| [entry.ending, entry.id] })

    out, = with_seams { run_cli(%w[yes skvr]) }
    assert_match(/\Askvr: already running \(pid 777, run card /, out)
    assert_equal 1, @spawned.size, "a live run is never started twice"
  end

  # A pid no process holds (a reaped child's).
  def reaped_pid
    pid = Process.spawn(RbConfig.ruby, "-e", "exit 0")
    Process.wait(pid)
    pid
  end

  def with_env(name, value)
    original = ENV.fetch(name, nil)
    ENV[name] = value
    yield
  ensure
    ENV[name] = original
  end

  def run_cli(argv)
    original = Nabu::Config.method(:load)
    config = @config
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end
end
