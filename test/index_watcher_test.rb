# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::IndexWatcher — index writers supervise themselves from a SEPARATE
# process (the incrementality review, R6): an in-process watchdog cannot
# fire while the GVL is held through one sqlite3_step, so the watcher is a
# forked subprocess sampling the writer (process state + heartbeat-file
# tick age). Stalled ticks earn a heartbeat line; the deadline kills the
# writer and runs the hygiene an ensure-block cannot.
class IndexWatcherTest < Minitest::Test
  Watcher = Nabu::IndexWatcher
  Indexer = Nabu::Store::Indexer
  Intents = Nabu::Store::EngineIntents

  def setup
    @dir = Dir.mktmpdir("nabu-watcher")
    @fulltext_path = File.join(@dir, "fulltext.sqlite3")
    @heartbeat = File.join(@dir, "writer.heartbeat")
    @log = File.join(@dir, "watcher.log")
  end

  def teardown
    [@writer, @watcher_pid].compact.each do |pid|
      Process.kill(:KILL, pid)
      Process.wait(pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end
    FileUtils.rm_rf(@dir)
  end

  # -- fork hygiene ----------------------------------------------------------

  # The sqlite3 gem (2.10.x) warns in every forked child about writable
  # handles the fork inherited, then discards them. The watcher's fork is
  # deliberate and touches no inherited connection by construction, so the
  # warning is noise on every supervised sync a user runs — suppressed for
  # this fork alone (the parse-pool precedent).
  def test_the_watcher_fork_stays_silent_about_inherited_sqlite_handles
    skip "sqlite3 gem without fork safety" unless defined?(SQLite3::ForkSafety)

    held = SQLite3::Database.new(File.join(@dir, "held-writable.sqlite3"))
    w = watcher(writer_pid: Process.pid, deadline: 30)
    _out, err = capture_subprocess_io do
      @watcher_pid = w.start!
      w.stop!
      @watcher_pid = nil
    end
    refute_match(/inherited from a forked process/, err,
                 "the watcher child uses no inherited connection — the gem's fork warning must not reach the user")
  ensure
    held&.close
  end

  # -- the kill policy --------------------------------------------------------

  # The default never kills on wall time: an estimate is one past run
  # (2026-12-08: a 15-minute kill armed off a ledger estimate taken when
  # the source was a seventh of its size killed the writer at 3,446,000
  # of 3,446,025 rows). Only a typed --deadline arms a wall-clock kill.
  def test_no_estimate_ever_arms_a_wall_clock_kill
    assert_nil Watcher.deadline_for
    assert_nil Watcher.deadline_for(override_minutes: nil)
  end

  def test_an_explicit_deadline_is_a_wall_clock_kill_and_zero_disables_it
    assert_equal 600, Watcher.deadline_for(override_minutes: 10)
    assert_nil Watcher.deadline_for(override_minutes: 0)
  end

  def test_the_stall_kill_arms_by_default_and_never_on_a_no_kill_command_or_deadline_zero
    assert_equal Watcher::STALL_KILL_SECONDS, Watcher.stall_kill_for
    assert_equal Watcher::STALL_KILL_SECONDS, Watcher.stall_kill_for(override_minutes: 10)
    assert_nil Watcher.stall_kill_for(override_minutes: 0), "--deadline 0 means never kill"
    assert_nil Watcher.stall_kill_for(arm_default: false), "a rebuild arms no kill unless asked"
  end

  def test_the_unarmed_default_announces_itself_as_a_policy_not_a_gap
    line = Watcher.arming_line(deadline: nil, estimate: 3_600, kill_default: false)
    assert_match(/heartbeats only — this command arms no kill by default/, line)
    assert_match(/--deadline MINUTES arms one/, line)
  end

  def test_the_default_arming_line_names_the_stall_kill_and_the_estimate_only_as_the_overrun_basis
    line = Watcher.arming_line(deadline: nil, estimate: 360, stall_kill: Watcher::STALL_KILL_SECONDS)
    assert_match(/armed — kills the writer only after 30m00s with NO progress/, line)
    assert_match(/a slow writer is never killed; ledger estimate ~6m00s, an OVERRUN line past 2x it/, line)
  end

  # A typed --deadline is the kill's basis — the line says so, never
  # "the ledger's estimate" (the sync line once named the estimate even
  # when the deadline came from the flag).
  def test_an_explicit_deadline_names_the_flag_as_its_basis
    line = Watcher.arming_line(deadline: 1_800, estimate: 360, stall_kill: Watcher::STALL_KILL_SECONDS)
    assert_match(/armed — kills the writer at 30m00s wall clock \(--deadline\), or after 30m00s with NO progress/,
                 line)
    refute_match(/the ledger's/, line)
  end

  def test_ps_cpu_times_parse_in_every_shape
    assert_in_delta 1.23, Watcher.cpu_seconds("0:01.23")
    assert_in_delta 3_723, Watcher.cpu_seconds("01:02:03")
    assert_in_delta 86_400 + 3_723, Watcher.cpu_seconds("1-01:02:03")
  end

  def test_the_estimate_sums_each_stages_latest_ledger_row
    ledger = Nabu::Store::Ledger.open!(File.join(@dir, "history.sqlite3"))
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "pap", stage: "index_slice", seconds: 100)
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "pap", stage: "index_slice", seconds: 40)
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "pap", stage: "fts_merge", seconds: 20)
    Nabu::Store::StageTimings.record!(ledger, kind: "sync", scope: "other", stage: "index_slice", seconds: 999)

    assert_in_delta 60.0, Watcher.ledger_estimate(ledger, kind: "sync", scopes: %w[pap])
    assert_nil Watcher.ledger_estimate(ledger, kind: "sync", scopes: %w[nobody])
  ensure
    ledger&.disconnect
  end

  # -- the heartbeat tee ------------------------------------------------------

  def test_the_tee_writes_every_progress_event_to_the_heartbeat_file
    seen = []
    inner = Nabu::ProgressReporter.new(on_stage: ->(label, _eta) { seen << label })
    teed = Watcher.tee(inner, Watcher::Heartbeat.new(@heartbeat, min_interval: 0))
    teed.stage("index slice: pap")
    teed.load_tick(2_000, 0)

    assert_equal ["index slice: pap"], seen, "the CLI's own sink still fires"
    assert_match(/load_tick 2000/, File.read(@heartbeat))
  end

  # The statement seam (the CLI's once-a-minute ticker) survives the tee.
  def test_the_tee_keeps_the_statement_seam
    seen = []
    inner = Nabu::ProgressReporter.new(on_statement: lambda { |label, &work|
      seen << label
      work.call
    })
    teed = Watcher.tee(inner, Watcher::Heartbeat.new(@heartbeat, min_interval: 0))

    assert_equal 7, teed.statement("analyze: pap") { 7 }
    assert_equal ["analyze: pap"], seen
  end

  # The heartbeat keeps the last STAGE marker beside the last event, so a
  # stall inside a ticking stage still names the stage it is in.
  def test_the_heartbeat_keeps_the_last_stage_marker_under_later_ticks
    teed = Watcher.tee(Nabu::ProgressReporter.new, Watcher::Heartbeat.new(@heartbeat, min_interval: 0))
    teed.stage("index slice: pap")
    teed.load_tick(2_000, 0)

    lines = File.read(@heartbeat).lines.map(&:strip)
    assert_equal "load_tick 2000", lines.first, "the last event leads"
    assert_includes lines, "stage index slice: pap", "the stage marker survives the tick"
  end

  # A stage opened with a ledger estimate carries its budget beneath the
  # marker through later ticks; a stage opened without one clears it.
  def test_a_budgeted_stage_carries_its_budget_until_the_next_stage
    teed = Watcher.tee(Nabu::ProgressReporter.new, Watcher::Heartbeat.new(@heartbeat, min_interval: 0))
    teed.stage("fts+lemma reindex", eta: Nabu::Eta::Estimate.new(seconds: 600.4, basis_seconds: 600.4))
    teed.load_tick(2_000, 0)

    lines = File.read(@heartbeat).lines.map(&:strip)
    assert_equal "load_tick 2000", lines.first
    assert_match(/\Abudget \d+ 600\z/, lines.last)

    teed.stage("analyze", eta: Nabu::Eta::NONE)
    refute_match(/budget/, File.read(@heartbeat), "a stage without an estimate carries no budget")
  end

  def overrun_watcher(log: nil, echo: false)
    Watcher.new(writer_pid: Process.pid, heartbeat_path: @heartbeat, fulltext_path: @fulltext_path,
                label: "rebuild", deadline: nil, log_path: log, echo: echo)
  end

  # Past OVERRUN_FACTOR × the stage's estimate (floored), the watcher says
  # so ONCE per stage opening — informational, no kill.
  def test_an_overrun_stage_earns_one_line_past_twice_its_estimate
    opened = Time.now.to_i - (25 * 60)
    File.write(@heartbeat, "load_tick 4000\nstage fts+lemma reindex\nbudget #{opened} 600\n")
    w = overrun_watcher

    line = w.send(:overrun_line)
    assert_match(/OVERRUN — fts\+lemma reindex open 2\dm\d\ds, past 2× its ledger estimate \(~10m00s\)/, line)
    assert_match(/still running, no kill \(rebuild; writer pid #{Process.pid}, last tick/, line)
    assert_nil w.send(:overrun_line), "once per stage opening"

    File.write(@heartbeat, "stage links re-mine\nbudget #{Time.now.to_i - (11 * 60)} 600\n")
    assert_nil w.send(:overrun_line), "under twice the estimate stays quiet"
  end

  def test_the_overrun_floor_keeps_a_seconds_scale_estimate_quiet
    File.write(@heartbeat, "stage analyze\nbudget #{Time.now.to_i - 120} 5\n")
    assert_nil overrun_watcher.send(:overrun_line), "2m against a 5s estimate is under the 5m floor"
    File.write(@heartbeat, "stage analyze\n")
    assert_nil overrun_watcher.send(:overrun_line), "no budget, no clock"
  end

  def test_an_echoing_watcher_writes_its_lines_to_the_log_and_the_terminal
    _out, err = capture_io { overrun_watcher(log: @log, echo: true).send(:say, "index watcher: hello") }

    assert_match(/index watcher: hello/, err)
    assert_match(/\A\d{4}-\d\d-\d\d \d\d:\d\d:\d\dZ  index watcher: hello\n\z/, File.read(@log))
    _out, err = capture_io { overrun_watcher(log: @log).send(:say, "quiet") }
    assert_empty err, "a log without echo keeps the terminal clean"
  end

  def stall_line_for(heartbeat_text, label: "index refresh pap")
    File.write(@heartbeat, heartbeat_text)
    w = Watcher.new(writer_pid: Process.pid, heartbeat_path: @heartbeat, fulltext_path: @fulltext_path,
                    label: label, deadline: nil)
    w.send(:stall_line, 12 * 60)
  end

  # The stall line quotes the marker it saw, and suspects an fts5 merge
  # only when that marker is an index stage — a fetch that goes quiet is
  # a quiet fetch, not a merge.
  def test_a_stall_inside_an_index_stage_suspects_an_fts5_merge
    line = stall_line_for("load_tick 4000\nstage index slice: pap\n")

    assert_match(/last stage marker: index slice: pap/, line)
    assert_match(/fts5 merge suspected/, line)
  end

  # The full rebuild's narrated index stages (Ops::FulltextNarration) are
  # index stages too.
  def test_a_stall_inside_a_narrated_fulltext_stage_suspects_an_fts5_merge
    line = stall_line_for("load_tick 2000\nstage fulltext index — source 3 of 358: aed, 3,000 passages\n",
                          label: "rebuild")

    assert_match(/last stage marker: fulltext index — source 3 of 358: aed/, line)
    assert_match(/fts5 merge suspected/, line)
  end

  def test_a_stall_inside_a_fetch_stage_names_the_fetch_and_suspects_no_merge
    line = stall_line_for("fetch\nstage fetch: pap\n", label: "sync pap")

    assert_match(/last stage marker: fetch: pap/, line)
    refute_match(/fts5 merge/, line)
  end

  def test_a_stall_before_any_stage_quotes_the_run_opening
    line = stall_line_for("start sync pap\n", label: "sync pap")

    assert_match(/last stage marker: start sync pap/, line)
    refute_match(/fts5 merge/, line)
  end

  # The quiet tick (the full rebuild's, every minute): a writer inside ONE
  # long statement — a cjk lane merge, the rarity ranks, the lemma
  # rollups, the link stamping; up to 30 minutes silent on 2026-12-21 —
  # gets a line naming the stage it is in, long before the 10-minute
  # stall line. Excerpts of the 2026-12-21 rebuild log's own stage labels.
  def test_the_quiet_tick_names_the_stage_the_writer_is_inside
    File.write(@heartbeat, "load_tick 4164000\nstage sign coverage: stamping rarity ranks\n")
    w = Watcher.new(writer_pid: Process.pid, heartbeat_path: @heartbeat, fulltext_path: @fulltext_path,
                    label: "rebuild", deadline: nil, quiet_every: 60)
    line = w.send(:quiet_line, 180)

    # The writer's state is read live (this process's own) and can change
    # between two reads, so the line is matched with any state token.
    expected = Regexp.new(
      "\\Aindex watcher: still in sign coverage: stamping rarity ranks — no progress tick for 3m00s " \
      "\\(rebuild; writer pid #{Process.pid}, state \\S+, last: load_tick 4164000\\)\\z"
    )

    assert_match expected, line
  end

  def test_a_silent_writer_earns_a_quiet_tick_each_window_and_none_without_the_option
    @writer = spawn_stuck_writer
    File.write(@heartbeat, "stage lemma rollups\n")
    w = Watcher.new(writer_pid: @writer, heartbeat_path: @heartbeat, fulltext_path: @fulltext_path,
                    label: "rebuild", deadline: nil, log_path: @log, sample_seconds: 0.05, stall_seconds: 60,
                    heartbeat_every: 60, quiet_every: 0.2)
    @watcher_pid = w.start!
    sleep 0.9
    w.stop!
    @watcher_pid = nil

    quiet = File.read(@log).lines.grep(/still in lemma rollups — no progress tick for /)
    assert_operator quiet.size, :>=, 2, "one line per quiet window while the silence lasts"
    assert_operator quiet.size, :<=, 5, "never more than one per window"

    FileUtils.rm_f(@log)
    File.write(@heartbeat, "stage lemma rollups\n")
    w = Watcher.new(writer_pid: @writer, heartbeat_path: @heartbeat, fulltext_path: @fulltext_path,
                    label: "index refresh pap", deadline: nil, log_path: @log, sample_seconds: 0.05,
                    stall_seconds: 60, heartbeat_every: 60)
    @watcher_pid = w.start!
    sleep 0.5
    w.stop!
    @watcher_pid = nil
    refute File.exist?(@log), "no quiet ticks unless the command asks for them"
  end

  def test_a_stall_with_no_heartbeat_file_falls_back_to_the_run_label
    FileUtils.rm_f(@heartbeat)
    w = Watcher.new(writer_pid: Process.pid, heartbeat_path: @heartbeat, fulltext_path: @fulltext_path,
                    label: "index refresh pap", deadline: nil)
    line = w.send(:stall_line, 12 * 60)

    assert_match(/last stage marker: start index refresh pap/, line)
    assert_match(/fts5 merge suspected/, line, "an index command's opening is an index marker")
  end

  # -- the watcher against a fake writer --------------------------------------

  # A writer that never ticks and ignores SIGTERM — the GVL-held statement's
  # signature: only SIGKILL ends it.
  def spawn_stuck_writer
    reader, writer = IO.pipe
    pid = fork do
      reader.close
      trap("TERM") { nil }
      writer.puts "ready"
      writer.close
      sleep 60
      exit!(0)
    end
    writer.close
    reader.gets
    reader.close
    pid
  end

  # A writer that TICKS (freshens the heartbeat every 50ms) and ignores
  # SIGTERM: progressing work only a wall clock or SIGKILL ends.
  def spawn_ticking_writer
    heartbeat = @heartbeat
    fork do
      trap("TERM") { nil }
      loop do
        File.write(heartbeat, "load_tick 2000\nstage index slice: pap\n")
        sleep 0.05
      end
    end
  end

  def watcher(writer_pid:, deadline:, slug: nil, stall_kill: nil, estimate: nil, heal: nil)
    File.write(@heartbeat, "stage index slice: pap\n")
    Watcher.new(writer_pid: writer_pid, heartbeat_path: @heartbeat, fulltext_path: @fulltext_path,
                label: "index refresh pap", deadline: deadline, slug: slug, log_path: @log,
                sample_seconds: 0.05, stall_seconds: 0.2, heartbeat_every: 0.2, kill_grace: 0.3,
                stall_kill: stall_kill, estimate: estimate, overrun_floor: 0, overrun_every: 60, heal: heal)
  end

  def watcher_running?(pid) = Process.wait(pid, Process::WNOHANG).nil?

  # Play a platform without fork (the singleton-swap house pattern).
  def without_fork
    original = Watcher.method(:fork_available?)
    Watcher.define_singleton_method(:fork_available?) { false }
    yield
  ensure
    Watcher.define_singleton_method(:fork_available?, original)
  end

  # The fulltext a killed bulk write leaves: a journaled intent under the
  # writer's pid, deletemerge=0 applied, the slice marked finished by an
  # earlier run (the hygiene must re-open it as pending).
  def seed_killed_bulk_state(writer_pid)
    db = Nabu::Store.connect_fulltext(@fulltext_path)
    db.run(Indexer::CREATE_TABLE)
    Intents.journal!(db, table: Indexer::TABLE, restore: Indexer::DEFAULT_MERGE_SETTINGS, pid: writer_pid)
    Indexer.apply_merge_settings(db, Indexer::TABLE, Indexer::BULK_MERGE_SETTINGS)
    Indexer.mark_slice_pending!(db, "pap")
    Indexer.mark_slice_finished!(db, "pap")
    db.disconnect
  end

  def test_the_deadline_kills_a_stuck_writer_and_runs_the_hygiene
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    @watcher_pid = watcher(writer_pid: @writer, deadline: 0.6, slug: "pap").start!
    Process.wait(@watcher_pid)
    _, status = Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil

    assert_equal Signal.list.fetch("KILL"), status.termsig, "TERM was ignored, so the watcher escalated to KILL"
    log = File.read(@log)
    assert_match(/no progress tick for .* fts5 merge suspected/, log, "the stall earned a heartbeat line first")
    assert_match(/deadline .* passed — killing the writer \(pid #{status.pid}\)/, log)
    assert_match(/hygiene: engine config restored, WAL truncated, slice pap left pending/, log)

    db = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)
    assert_equal 10, db[:passages_fts_config].where(k: "deletemerge").get(:v), "deletemerge restored"
    assert_empty db[Intents::TABLE].all
    assert Indexer.slice_pending?(db, "pap"), "the killed slice reads pending — index refresh heals it"
    db.disconnect
    refute File.exist?("#{@fulltext_path}-wal") && File.size("#{@fulltext_path}-wal").positive?,
           "the WAL was truncated"
  end

  # THE ORDER (2026-12-08): a writer making progress is never killed.
  # It ticks well past twice its estimate: the OVERRUN line prints, the
  # writer lives.
  def test_a_writer_ticking_past_its_estimate_is_never_killed
    @writer = spawn_ticking_writer
    w = watcher(writer_pid: @writer, deadline: nil, stall_kill: 0.5, estimate: 0.1)
    @watcher_pid = w.start!
    sleep 1.5 # three stall windows, fifteen estimates

    assert watcher_running?(@watcher_pid), "the watcher still watches"
    assert Watcher.alive?(@writer), "a ticking writer is never killed, however far past its estimate"
    log = File.read(@log)
    assert_match(/OVERRUN — index refresh pap running .*, past 2× its ledger estimate .*still running, no kill/, log)
    refute_match(/killing/, log)
    w.stop!
    @watcher_pid = nil
  end

  # No tick, no index-file write, no CPU for the stall window: the writer
  # is blocked, not slow — the stall kill fires, the hygiene leaves the
  # slice pending and names the one command that heals it.
  def test_a_writer_with_no_progress_for_the_stall_window_is_killed
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    @watcher_pid = watcher(writer_pid: @writer, deadline: nil, slug: "pap", stall_kill: 0.5).start!
    Process.wait(@watcher_pid)
    _, status = Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil

    assert_equal Signal.list.fetch("KILL"), status.termsig
    log = File.read(@log)
    assert_match(/no progress for .* no heartbeat tick, no write to fulltext.sqlite3 or its WAL, no CPU .* killing it/,
                 log)
    assert_match(%r{slice pap left pending — heal: bin/nabu index refresh pap\z}, log.lines.last.chomp)
    db = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)
    assert Indexer.slice_pending?(db, "pap")
    db.disconnect
  end

  # A hand-started sync is the writer the watcher kills, so it cannot run
  # the heal itself: the watcher starts it once, detached, after the
  # hygiene — as a detached load heals its own dead index step — and says
  # where it logs. A deadline kill (the operator's own limit) never heals.
  def test_a_stall_killed_writer_with_a_heal_starts_it_once_detached
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    marker = File.join(@dir, "healed")
    heal_log = File.join(@dir, "heal.log")
    heal = Watcher::Heal.new(argv: [RbConfig.ruby, "-e", "File.write(#{marker.inspect}, ARGV.join(' '))", "pap"],
                             log_path: heal_log)
    @watcher_pid = watcher(writer_pid: @writer, deadline: nil, slug: "pap", stall_kill: 0.5, heal: heal).start!
    Process.wait(@watcher_pid)
    Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil

    log = File.read(@log)
    assert_match(/slice pap left pending/, log)
    assert_match(/HEAL pap: the writer was killed on a stall — running the index refresh once more, detached /, log)
    assert_match(%r{\(pid \d+, log #{Regexp.escape(heal_log)}\); if it fails too, heal with: bin/nabu index refresh},
                 log)
    deadline = Time.now + 5
    sleep 0.05 until File.exist?(marker) || Time.now > deadline
    assert_equal "pap", File.read(marker), "the heal ran"
  end

  def test_a_deadline_kill_never_starts_the_heal
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    heal = Watcher::Heal.new(argv: [RbConfig.ruby, "-e", "exit"], log_path: File.join(@dir, "heal.log"))
    @watcher_pid = watcher(writer_pid: @writer, deadline: 0.6, slug: "pap", heal: heal).start!
    Process.wait(@watcher_pid)
    Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil
    refute_match(/HEAL/, File.read(@log), "the operator's own limit is never healed")
  end

  # An fts5 merge or a shadow build ticks nothing for minutes but WRITES
  # the index file: file growth alone is progress, and the stall clock
  # starts only once the writes stop.
  def test_index_file_growth_alone_counts_as_progress
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    @watcher_pid = watcher(writer_pid: @writer, deadline: nil, slug: "pap", stall_kill: 0.5).start!
    db = Nabu::Store.connect_fulltext(@fulltext_path)
    db.create_table(:growth) { String :payload }
    15.times do
      db[:growth].insert(payload: "x" * 4_096)
      sleep 0.1
    end
    assert watcher_running?(@watcher_pid), "a writer whose index file keeps growing is not stalled"
    assert Watcher.alive?(@writer)
    db.disconnect

    Process.wait(@watcher_pid)
    _, status = Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil
    assert_equal Signal.list.fetch("KILL"), status.termsig, "once the writes stop, the stall clock runs out"
  end

  # A read-heavy phase (a sidecar diff walk, a census snapshot, a sort
  # spilling to the temp dir) ticks nothing and writes nothing inside one
  # statement, but burns CPU: the writer's process tree spending CPU is
  # progress too.
  def test_cpu_spent_by_the_writer_counts_as_progress
    @writer = fork do
      trap("TERM") { nil }
      loop { nil }
    end
    # `ps` reports CPU time to the whole second on Linux (hundredths on
    # macOS), so the stall window must span more than one such step.
    w = watcher(writer_pid: @writer, deadline: nil, stall_kill: 3.0)
    @watcher_pid = w.start!
    sleep 5

    assert watcher_running?(@watcher_pid)
    assert Watcher.alive?(@writer), "a writer burning CPU is working, not blocked"
    w.stop!
    @watcher_pid = nil
  end

  # The operator's typed --deadline stays a wall-clock kill: their choice,
  # progress or not.
  def test_an_explicit_deadline_still_kills_a_progressing_writer_at_the_wall_clock
    @writer = spawn_ticking_writer
    @watcher_pid = watcher(writer_pid: @writer, deadline: 0.6, stall_kill: 30).start!
    Process.wait(@watcher_pid)
    _, status = Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil

    assert_equal Signal.list.fetch("KILL"), status.termsig
    assert_match(/deadline .* passed — killing the writer/, File.read(@log))
  end

  # A writer QUEUED at the catalog write window is waiting, not working:
  # while the heartbeat's last event is the window's waiting line the kill
  # clock pauses — the deadline prices the writer's own work, and the
  # holder it waits on runs under its own watcher. Once real work ticks
  # again the clock resumes and the deadline fires on work time alone.
  def test_the_deadline_clock_pauses_while_the_writer_waits_at_the_write_window
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    w = watcher(writer_pid: @writer, deadline: 0.6, slug: "pap") # (re)writes the heartbeat file
    File.write(@heartbeat,
               "note catalog write window: pap waiting on lit's writer (pid 1, held 2s)\nstage index slice: pap\n")
    @watcher_pid = w.start!
    sleep 1.4 # over twice the nominal deadline — the clock must be paused
    assert_nil Process.wait(@watcher_pid, Process::WNOHANG),
               "the watcher must still be running: its deadline clock pauses while the writer is queued"

    File.write(@heartbeat, "stage index slice: pap\n") # work resumes — so does the clock
    Process.wait(@watcher_pid)
    _, status = Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil

    assert_equal Signal.list.fetch("KILL"), status.termsig, "the resumed clock still kills the stuck writer"
    assert_match(/queued at the catalog write window excluded from the clock/, File.read(@log),
                 "the kill line accounts for the excluded queue time")
  end

  # A wave refresh (index refresh A B) supervises several slugs: a killed
  # wave leaves every member's slice pending for the next refresh to heal.
  def test_the_hygiene_after_a_killed_wave_leaves_every_member_pending
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    @watcher_pid = watcher(writer_pid: @writer, deadline: 0.6, slug: %w[pap lit]).start!
    Process.wait(@watcher_pid)
    Process.wait2(@writer)
    @writer = nil
    @watcher_pid = nil

    assert_match(/hygiene: engine config restored, WAL truncated, slices pap, lit left pending/, File.read(@log))
    db = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)
    assert Indexer.slice_pending?(db, "pap")
    assert Indexer.slice_pending?(db, "lit")
    db.disconnect
  end

  def test_a_stopped_watcher_leaves_the_writer_and_the_index_alone
    @writer = spawn_stuck_writer
    seed_killed_bulk_state(@writer)
    w = watcher(writer_pid: @writer, deadline: 30)
    @watcher_pid = w.start!
    w.stop!
    @watcher_pid = nil

    assert Watcher.alive?(@writer), "a clean stop never touches the writer"
    db = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)
    assert_equal 0, db[:passages_fts_config].where(k: "deletemerge").get(:v), "no hygiene on a clean stop"
    db.disconnect
  end

  def test_supervise_runs_the_block_under_a_watcher_and_stops_it
    beat = nil
    result = Watcher.supervise(label: "index refresh pap", fulltext_path: @fulltext_path,
                               heartbeat_path: @heartbeat, deadline: nil, log_path: @log) do |hook|
      hook.call(Nabu::ProgressReporter.new).stage("index slice: pap")
      beat = File.read(@heartbeat)
      :done
    end

    assert_equal :done, result
    assert_match(/stage index slice: pap/, beat, "the tee fed the heartbeat while the block ran")
    refute File.exist?(@heartbeat), "a clean finish removes the heartbeat file"
    refute File.exist?(@log), "a clean stop says nothing"
  end

  # -- platforms without fork (Windows Ruby) -----------------------------------

  # Windows Ruby has no fork: every sync runs under the watcher, so a fork
  # there would end the first sync a Windows user ever runs with
  # NotImplementedError. Without fork the writer runs unsupervised — the
  # block still runs and the heartbeat is still cleaned up — and the arming
  # line says so instead of promising a kill nobody can deliver.
  def test_without_fork_the_block_runs_unsupervised_and_says_so
    without_fork do
      result = Watcher.supervise(label: "sync cv-sardinian", fulltext_path: @fulltext_path,
                                 heartbeat_path: @heartbeat, deadline: 60) do |hook|
        hook.call(Nabu::ProgressReporter.new).stage("index slice: cv-sardinian")
        :done
      end

      assert_equal :done, result
      refute File.exist?(@heartbeat), "the heartbeat file is cleaned up as on a supervised run"
      assert_nil watcher(writer_pid: Process.pid, deadline: 30).start!, "no fork, no watcher pid"
      line = Watcher.arming_line(deadline: 60, estimate: nil, stall_kill: 900)
      assert_match(/no fork/, line)
      refute_match(/armed/, line, "no kill can be promised without a watcher process")
    end
  end

  def test_fork_availability_reads_the_platform
    assert_equal Process.respond_to?(:fork), Watcher.fork_available?
  end

  def test_a_writer_that_dies_on_its_own_still_gets_the_hygiene
    @writer = fork do
      sleep 0.3
      exit!(1)
    end
    seed_killed_bulk_state(@writer)
    @watcher_pid = watcher(writer_pid: @writer, deadline: nil, slug: "pap").start!
    Process.wait(@writer)
    @writer = nil
    Process.wait(@watcher_pid)
    @watcher_pid = nil

    assert_match(/writer \(pid \d+\) died without a clean finish/, File.read(@log))
    db = Nabu::Store.connect_fulltext(@fulltext_path, readonly: true)
    assert_equal 10, db[:passages_fts_config].where(k: "deletemerge").get(:v)
    db.disconnect
  end
end
