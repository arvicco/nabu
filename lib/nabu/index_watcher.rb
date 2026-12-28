# frozen_string_literal: true

require "fileutils"
require_relative "duration_format"
require_relative "process_probe"

module Nabu
  # Index writers supervise themselves (the incrementality review, R6).
  #
  # == Why a separate PROCESS
  #
  # The hours-class stalls of 2026-11 all ran inside ONE sqlite3_step: the
  # sqlite3 gem holds Ruby's GVL for the whole statement, so no thread,
  # timer or signal trap inside the writer can run until the engine
  # returns — the in-process watchdog was designed, measured dead, and
  # killed for exactly that reason. Supervision therefore lives in a tiny
  # forked WATCHER subprocess that never touches the writer's memory or
  # connections: it samples the writer from outside (the pid's ps state,
  # the age of the heartbeat file the writer's progress ticks keep fresh)
  # and acts through the kernel (signals) and fresh connections of its own.
  #
  # == What it does
  #
  #   - HEARTBEAT: once ticks stall for STALL_SECONDS it prints one line
  #     ("no progress tick for 12m — inside one statement …; last stage
  #     marker: index slice: …; fts5 merge suspected" — the merge is
  #     suspected only when the marker is an index stage) and repeats it
  #     every HEARTBEAT_EVERY while the stall lasts — a grind becomes a
  #     visible, timed event instead of a hang.
  #   - QUIET TICK (opt-in, +quiet_every+ — the full rebuild asks for one
  #     a minute): while ticks are silent, a short line naming the stage
  #     the writer is inside, once per window — the hours-long rebuild's
  #     one-statement stretches (a lane merge, the rarity ranks, the lemma
  #     rollups, the link stamping: up to 30 minutes silent on
  #     2026-12-21) read as a named, timed wait instead of a gap. It never
  #     joins the kill or overrun clocks.
  #   - THE STALL KILL (the default): the watcher never kills a writer
  #     that is making progress. It kills only after STALL_KILL_SECONDS in
  #     which the writer showed NO progress of any kind — no heartbeat
  #     tick, no write to the fulltext file or its WAL/journal (the size
  #     or mtime of either moving: an fts5 merge, the shadow build — a
  #     table inside the same file — and a checkpoint all write there
  #     while ticking nothing), and no CPU spent by the writer's process
  #     tree (the read-only phases: a sidecar diff walk, a census
  #     snapshot, a sort that spills to the temp dir — inside one
  #     GVL-held statement, nothing can tick) — and while it was not
  #     queued at the catalog write window. What is left is a writer
  #     that is blocked, not slow.
  #     WHY no wall clock by default (2026-12-08): an `index refresh`
  #     armed a 15-minute kill off a ledger estimate taken when the
  #     source was a seventh of its size, and killed the writer at
  #     3,446,000 of 3,446,025 rows; on 2026-11-21 the same clock killed
  #     a near-finished consolidation twice, and an hour-long shadow
  #     build three times — every kill discarded the whole build. An
  #     estimate is one past run: overrunning it is information (the
  #     OVERRUN line), never evidence of a hang.
  #   - DEADLINE: only when the operator types --deadline N (deadline_for)
  #     — then a wall-clock kill at N minutes, their explicit choice;
  #     --deadline 0 disables every kill, the stall kill included. A kill
  #     SIGTERMs the writer, and SIGKILLs it after KILL_GRACE_SECONDS — a
  #     GVL-held statement never runs the TERM handler, which is the point.
  #   - OVERRUN: the run's estimate (and each budgeted stage's) passed by
  #     OVERRUN_FACTOR prints one line, repeated every OVERRUN_EVERY while
  #     it lasts — "still running, no kill".
  #   - HYGIENE, after a kill or after the writer died on its own without a
  #     clean finish: the work its ensure-blocks never ran — a read-write
  #     connect (which replays the engine-config intent journal, restoring
  #     the persisted merge settings — Store::EngineIntents), a TRUNCATE
  #     checkpoint of the WAL, and the refreshed source's slice marker left
  #     honestly PENDING — its line names the one command that heals it
  #     (`bin/nabu index refresh SLUG`, no flags: a heal over a pending
  #     marker is never refused for length — IndexPreflight's heal note).
  #     A detached run (Ops::LongRuns::LoadRun) runs that heal itself,
  #     once, before it reports a failure; a sync started by hand, which
  #     the kill ends, has the watcher start it once, detached, after a
  #     stall kill (Heal).
  #
  # A clean finish (the supervised block returns or raises — its own
  # ensure-blocks ran) writes "stop" down a pipe; the watcher exits
  # without hygiene. A writer killed from outside closes the pipe without
  # the word (EOF) — and the ps probe catches a writer that is not the
  # pipe's owner (the suite's fake writers) — so death without a clean
  # finish always earns the hygiene. The watcher ignores SIGINT: a ^C
  # reaches the whole process group, and the writer's own ensure path
  # still ends in a clean stop.
  #
  # Dependency-free by construction: fork, a pipe, File.mtime and ps.
  class IndexWatcher
    include DurationFormat

    # The heal a stall kill starts once (+heal+ on #initialize): the argv
    # of the index refresh over the pending slice and the file its output
    # goes to. A hand-started sync is itself the writer the kill ends, so
    # it cannot retry; the watcher starts the heal detached, in a process
    # group of its own, and names its pid and log — the shape a detached
    # load heals its own dead index step in (Ops::LongRuns::LoadRun).
    Heal = Data.define(:argv, :log_path)

    # Tick silence before the first stall line, and its repeat cadence.
    # The writer ticks per 2,000-row batch and per stage; a quiet minute is
    # normal, ten is one statement grinding.
    STALL_SECONDS = 10 * 60
    HEARTBEAT_EVERY = 5 * 60
    # How often the watcher samples; small against any stall it reports.
    SAMPLE_SECONDS = 15
    # The stage labels (and index-command openings) whose silence reads as
    # an fts5 merge in the stall line: the indexer's slice/delta/heal/wave
    # stages and shadow builds, the lanes, the closure, the governor and
    # consolidation loops. Any other marker (a fetch, a parse) is quoted
    # without the suspicion.
    INDEX_MARKER = Regexp.union(
      /\A(?:start )?index (?:slice|delta|heal|wave|refresh|maintain|doctor)/,
      /\A(?:trigram lane|cjk bigram lane|reflex root closure|sign coverage|fts|passages_fts|consolidat)/,
      /\Afulltext index\b/
    )
    # A writer QUEUED at the catalog write window (its last heartbeat event
    # is the window's waiting announcement) is waiting, not working — that
    # time is excluded from the kill clocks (the stall kill reads it as
    # not-stalled). The holder it waits on runs under its own watcher.
    WAITING_EVENT = /\Anote catalog write window: .+ waiting on /
    # The suggested explicit deadline's ratio over a priced total (the
    # preflight's refusals name `--deadline N` sized by it) — a ledger
    # estimate is one past run, so a hand-typed killer stands well back.
    DEADLINE_FACTOR = 2.5
    MIN_DEADLINE_SECONDS = 15 * 60
    KILL_GRACE_SECONDS = 30
    # The stall kill's window (class note): this long with NO progress of
    # any kind — tick, index-file write, process-tree CPU — before a kill.
    # Three times the first stall line's threshold, so the stall lines at
    # 10, 15, 20 and 25 minutes have announced it; a working writer shows
    # one of the three signals within seconds (a tick per 2,000-row batch,
    # a WAL append per commit, CPU continuously), so only a BLOCKED writer
    # can go this long without any.
    STALL_KILL_SECONDS = 30 * 60
    # The OVERRUN line: a run (or a stage that announced a ledger
    # estimate) still open at OVERRUN_FACTOR × it earns one line, again
    # every OVERRUN_EVERY while it lasts — informational, never a kill.
    # const: a policy ratio and floor, not a corpus measurement — floored
    # so a seconds-scale estimate cannot shout over cache noise.
    OVERRUN_FACTOR = 2
    OVERRUN_FLOOR_SECONDS = 5 * 60
    OVERRUN_EVERY = 30 * 60
    # The files whose size or mtime moving counts as progress: the
    # fulltext file itself (the shadow build writes a table inside it)
    # and its WAL / rollback journal. Never the -shm: readers touch it.
    PROGRESS_SUFFIXES = ["", "-wal", "-journal"].freeze

    # The WALL-CLOCK kill deadline in seconds, or nil: only an explicit
    # positive --deadline arms one (class note — the default never kills
    # on wall time; an estimate is never a kill basis).
    def self.deadline_for(override_minutes: nil)
      override_minutes.to_f.positive? ? override_minutes.to_f * 60 : nil
    end

    # The stall kill's window in seconds, or nil: armed by default;
    # disabled by an explicit --deadline 0 (never kill) and by a command
    # whose default arms no kill at all (+arm_default+ false — the
    # rebuilds: an hours-long owner-fired run is never killed unasked).
    def self.stall_kill_for(override_minutes: nil, arm_default: true)
      return nil if !override_minutes.nil? && !override_minutes.to_f.positive?
      return nil unless arm_default

      STALL_KILL_SECONDS
    end

    # The stage ledger's estimate for a command: the sum of the LATEST row
    # of every (scope, stage) recorded under +kind+ for +scopes+ (nil =
    # every scope). nil when the ledger has no history for them.
    # +stages+ (nil = all) narrows to the stages the command actually runs
    # (an index refresh runs a sync's index stages, never its fetch/load).
    def self.ledger_estimate(ledger, kind:, scopes: nil, stages: nil)
      return nil unless Store::StageTimings.table?(ledger)

      rows = ledger[Store::StageTimings::TABLE].where(kind: kind)
      rows = rows.where(scope: scopes) if scopes
      rows = rows.where(stage: stages) if stages
      latest = rows.group(:scope, :stage).select { max(:id).as(:id) }
      total = ledger[Store::StageTimings::TABLE].where(id: latest).sum(:seconds)
      total&.positive? ? total.to_f : nil
    end

    def self.alive?(pid) = ProcessProbe.alive?(pid)

    # Windows Ruby has no fork (Process.respond_to?(:fork) is false there).
    # The watcher is a forked child by design, so on such a platform the
    # writer runs unsupervised — the supervised block still runs, and the
    # arming line says plainly that nothing watches it.
    def self.fork_available? = Process.respond_to?(:fork)

    NO_FORK_LINE = "index watcher: off — this platform has no fork, so the writer runs unsupervised " \
                   "(no stall kill, no heartbeat or overrun lines)"

    # The one command that heals a pending slice: no flags — a heal over
    # a pending marker is never refused for length (IndexPreflight).
    def self.heal_command(slugs) = "bin/nabu index refresh #{Array(slugs).join(' ')}"

    # ps's cumulative CPU time ("[[dd-]hh:]mm:ss[.cc]") as seconds.
    def self.cpu_seconds(text)
      days, clock = text.include?("-") ? text.split("-", 2) : [0, text]
      parts = clock.split(":").map(&:to_f).reverse
      (days.to_i * 86_400) + parts[0].to_f + (parts[1].to_f * 60) + (parts[2].to_f * 3_600)
    end

    # The one line a supervised command opens with: what the watcher will
    # do, and on what basis. The CLI prints it whenever a wall-clock kill
    # is armed (the operator's --deadline), and the default (the stall
    # kill, or heartbeats only) on a tty alone — honesty on a screen,
    # never noise on every logged sync (the P78-r3 rule); the watcher's
    # own stall, overrun and kill lines reach the log when they fire. A
    # wall-clock deadline only ever comes from --deadline, so the line
    # names the flag as its basis — the ledger estimate is named only as
    # what the OVERRUN line measures against.
    def self.arming_line(deadline:, estimate:, stall_kill: nil, kill_default: true)
      return NO_FORK_LINE unless fork_available?

      fmt = Object.new.extend(DurationFormat)
      overrun = ""
      overrun = "; ledger estimate ~#{fmt.format_duration(estimate)}, an OVERRUN line past #{OVERRUN_FACTOR}x it" if
        estimate
      stall = "after #{fmt.format_duration(stall_kill)} with NO progress (no tick, no index-file write, no CPU)" if
        stall_kill
      if deadline
        also = stall ? ", or #{stall}" : ""
        return "index watcher: armed — kills the writer at #{fmt.format_duration(deadline)} wall clock " \
               "(--deadline)#{also}#{overrun}; --deadline 0 disables"
      end
      if stall
        return "index watcher: armed — kills the writer only #{stall}; a slow writer is never killed" \
               "#{overrun}; --deadline 0 disables"
      end
      unless kill_default
        return "index watcher: heartbeats only — this command arms no kill by default " \
               "(--deadline MINUTES arms one)"
      end

      "index watcher: heartbeats only — --deadline 0: no kill"
    end

    # The sync stages an index refresh runs (Indexer.refresh_source!'s
    # timed stages; a dictionary sync's closure re-walk included). The
    # shadow builds are arrival events (Store::IndexCostClasses), never
    # summed in from history here: a sync cannot know before its load
    # whether one fires, and an `index refresh` prices the one it will
    # pay from its forecast instead (IndexPreflight.gate!'s return).
    REFRESH_STAGES = %w[index_slice postings_swaps fts_merge reflex_closure reflex_rewalk].freeze

    # Run the block as the supervised writer: a watcher forked over THIS
    # process, the heartbeat file fed through the progress tee the block
    # receives (call it on the command's reporter), and a clean stop —
    # heartbeat file removed — however the block ends.
    # +stall_kill+ (seconds, nil = none) arms the stall kill; +estimate+
    # (seconds, nil = none) is the run's ledger estimate the OVERRUN line
    # measures against.
    def self.supervise(label:, fulltext_path:, deadline:, heartbeat_path: nil, slug: nil, log_path: nil,
                       echo: false, stall_kill: nil, estimate: nil, quiet_every: nil, heal: nil)
      heartbeat_path ||= File.join(File.dirname(fulltext_path), ".index-writer-#{Process.pid}.heartbeat")
      FileUtils.mkdir_p(File.dirname(heartbeat_path))
      heartbeat = Heartbeat.new(heartbeat_path)
      heartbeat.beat!("start #{label}")
      watcher = new(writer_pid: Process.pid, heartbeat_path: heartbeat_path, fulltext_path: fulltext_path,
                    label: label, deadline: deadline, slug: slug, log_path: log_path, echo: echo,
                    stall_kill: stall_kill, estimate: estimate, quiet_every: quiet_every, heal: heal)
      watcher.start!
      begin
        yield ->(progress) { tee(progress, heartbeat) }
      ensure
        watcher.stop!
        FileUtils.rm_f(heartbeat_path)
      end
    end

    # A ProgressReporter that freshens the heartbeat on every event, then
    # hands it to +progress+'s own sinks unchanged.
    def self.tee(progress, heartbeat)
      progress ||= ProgressReporter.new
      ProgressReporter.new(
        on_fetch_line: lambda { |line|
          heartbeat.tick!("fetch")
          progress.on_fetch_line&.call(line)
        },
        on_load_tick: lambda { |processed, errored|
          heartbeat.tick!("load_tick #{processed}")
          progress.on_load_tick&.call(processed, errored)
        },
        on_stage: lambda { |label, eta|
          heartbeat.beat!("stage #{label}", budget: eta&.real? ? eta.seconds : nil)
          progress.on_stage&.call(label, eta)
        },
        on_note: lambda { |line|
          heartbeat.beat!("note #{line}")
          progress.on_note&.call(line)
        },
        on_explain: progress.on_explain,
        on_statement: progress.on_statement
      )
    end

    # The writer's side of the heartbeat: the file's mtime IS the tick age
    # the watcher reads, its content the last event (for the stall line)
    # and, beneath it, the last STAGE marker ("start <label>" until the
    # first stage) — so a stall after a stage's batch ticks still names
    # the stage it is in. Stage/note events always write; per-document
    # ticks are throttled to one write per +min_interval+ so a hot load
    # loop pays nothing. A stage opened with a ledger estimate (+budget+,
    # seconds) also carries a "budget <wall epoch at open> <seconds>" line
    # beneath the marker — the watcher's overrun clock; a stage opened
    # without one clears it, so a budget never outlives its stage.
    class Heartbeat
      MARKER = /\A(?:stage|start) /
      BUDGET = /\Abudget (\d+) (\d+)\z/

      def initialize(path, min_interval: 1.0)
        @path = path
        @min_interval = min_interval
        @last = nil
        @marker = nil
        @budget = nil
      end

      def beat!(line, budget: nil)
        if line.match?(MARKER)
          @marker = line
          @budget = budget&.positive? ? "budget #{Time.now.to_i} #{budget.round}" : nil
        end
        lines = [line, (@marker unless @marker.nil? || @marker == line), @budget].compact
        File.write(@path, "#{lines.join("\n")}\n")
        @last = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def tick!(line)
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        return if @last && now - @last < @min_interval

        beat!(line)
      end
    end

    def initialize(writer_pid:, heartbeat_path:, fulltext_path:, label:, deadline:, slug: nil, log_path: nil,
                   echo: false, sample_seconds: SAMPLE_SECONDS, stall_seconds: STALL_SECONDS,
                   heartbeat_every: HEARTBEAT_EVERY, kill_grace: KILL_GRACE_SECONDS, stall_kill: nil,
                   estimate: nil, overrun_floor: OVERRUN_FLOOR_SECONDS, overrun_every: OVERRUN_EVERY,
                   quiet_every: nil, heal: nil)
      @quiet_every = quiet_every&.positive? ? quiet_every : nil
      @heal = heal
      @writer_pid = writer_pid
      @heartbeat_path = heartbeat_path
      @fulltext_path = fulltext_path
      @label = label
      @deadline = deadline
      @slug = slug
      @log_path = log_path
      @echo = echo
      @sample = sample_seconds
      @stall = stall_seconds
      @heartbeat_every = heartbeat_every
      @kill_grace = kill_grace
      @stall_kill = stall_kill
      @estimate = estimate&.positive? ? estimate : nil
      @overrun_floor = overrun_floor
      @overrun_every = overrun_every
    end

    # Fork the watcher; returns its pid — nil where the platform has no
    # fork (fork_available?), and #stop! is then a no-op.
    def start!
      return nil unless self.class.fork_available?

      reader, @stop_writer = IO.pipe
      @pid = quiet_sqlite_fork_warning do
        fork do
          @stop_writer.close
          trap("INT", "IGNORE")
          begin
            watch(reader)
          ensure
            exit!(0) # never the writer's at_exit handlers (a suite, a CLI)
          end
        end
      end
      reader.close
      @pid
    end

    # The sqlite3 gem (2.10.x) warns in the child about every writable
    # handle the fork inherited, then discards it. This fork is deliberate
    # and the child touches no inherited connection by construction (pipe +
    # File.mtime + ps only), so the warning is silenced for it alone — any
    # other fork in the process still warns. The parse-pool precedent.
    def quiet_sqlite_fork_warning
      return yield unless defined?(SQLite3::ForkSafety)

      previous = SQLite3::ForkSafety.instance_variable_get(:@suppress)
      SQLite3::ForkSafety.suppress_warnings!
      begin
        yield
      ensure
        SQLite3::ForkSafety.instance_variable_set(:@suppress, previous)
      end
    end

    # The clean finish: tell the watcher, reap it.
    def stop!
      return if @pid.nil?

      begin
        @stop_writer.write("stop\n")
        @stop_writer.close
      rescue IOError, Errno::EPIPE
        nil # the watcher already left (its deadline fired, or it was killed)
      end
      begin
        Process.wait(@pid)
      rescue Errno::ECHILD
        nil
      end
      @pid = nil
    end

    private

    def watch(stop_reader)
      started = now
      last_line = last_quiet = nil
      waited = 0.0
      last_sample = started
      @last_progress = started
      @signature = progress_signature
      loop do
        return if stopped?(stop_reader)
        return writer_died! unless self.class.alive?(@writer_pid)

        sample = now
        waiting = waiting_at_write_window?
        waited += sample - last_sample if waiting
        last_sample = sample
        @last_progress = sample if progressed? || waiting
        age = tick_age(started)
        if age >= @stall && (last_line.nil? || now - last_line >= @heartbeat_every)
          say(stall_line(age))
          last_line = last_quiet = now
        elsif quiet_due?(age, last_quiet)
          say(quiet_line(age))
          last_quiet = now
        end
        [overrun_line, run_overrun_line(sample - started - waited)].compact.each { |line| say(line) }
        return deadline!(waited) if @deadline && now - started - waited >= @deadline
        return stall_kill! if @stall_kill && now - @last_progress >= @stall_kill
      end
    end

    # == Progress (the stall kill's evidence — class note)
    #
    # One sample's signature: the heartbeat's mtime (a tick), each
    # PROGRESS_SUFFIXES file's size and mtime (an index-file write), and
    # the CPU seconds of the writer's process tree (work inside a
    # statement that writes nothing yet). Any change between samples is
    # progress.
    def progress_signature
      files = PROGRESS_SUFFIXES.map do |suffix|
        stat = File.stat("#{@fulltext_path}#{suffix}")
        [stat.size, stat.mtime]
      rescue Errno::ENOENT
        nil
      end
      heartbeat = begin
        File.mtime(@heartbeat_path)
      rescue Errno::ENOENT
        nil
      end
      [heartbeat, files, tree_cpu_seconds]
    end

    def progressed?
      current = progress_signature
      moved = current != @signature
      @signature = current
      moved
    end

    # The CPU seconds the writer and its descendants (a parse pool, a
    # git subprocess) have spent — the watcher's own subtree excluded (it
    # is the writer's child, and its sampling is no writer progress).
    # nil when ps cannot answer (no evidence either way: unchanged).
    def tree_cpu_seconds
      table = Shell.run("ps", "-A", "-o", "pid=,ppid=,time=").lines.filter_map do |line|
        pid, ppid, time = line.split
        [pid.to_i, ppid.to_i, self.class.cpu_seconds(time)] if time
      end
      children = table.group_by { |_, ppid, _| ppid }
      cpu = table.to_h { |pid, _, seconds| [pid, seconds] }
      total = 0.0
      queue = [@writer_pid]
      until queue.empty?
        pid = queue.shift
        next if pid == Process.pid

        total += cpu.fetch(pid, 0.0)
        queue.concat(children.fetch(pid, []).map(&:first))
      end
      total
    rescue Shell::Error
      nil
    end

    # The stall kill (class note): no progress of any kind for the window.
    def stall_kill!
      say("index watcher: no progress for #{format_duration(@stall_kill)} — no heartbeat tick, no write to " \
          "#{File.basename(@fulltext_path)} or its WAL, no CPU in the writer's process tree, not queued at the " \
          "write window: the writer is blocked, not slow — killing it (pid #{@writer_pid})")
      kill_writer!
      hygiene!
      start_heal! if @heal
    end

    # Starts the Heal (class note on Heal).
    def start_heal!
      FileUtils.mkdir_p(File.dirname(@heal.log_path))
      pid = Process.spawn(*@heal.argv, in: File::NULL, out: [@heal.log_path, "a"], err: %i[child out], pgroup: true)
      Process.detach(pid)
      say("index watcher: HEAL #{Array(@slug).join(', ')}: the writer was killed on a stall — running the index " \
          "refresh once more, detached (pid #{pid}, log #{@heal.log_path}); if it fails too, heal with: " \
          "#{self.class.heal_command(@slug)}")
    rescue SystemCallError => e
      say("index watcher: the heal could not start (#{e.message}) — heal with: #{self.class.heal_command(@slug)}")
    end

    # The run-level OVERRUN line (class note): the run still open past
    # OVERRUN_FACTOR × its estimate (+work+: seconds since the watch began,
    # write-window queueing excluded), floored; repeated every
    # +overrun_every+; nil otherwise.
    def run_overrun_line(work)
      return nil if @estimate.nil? || work < [@estimate * OVERRUN_FACTOR, @overrun_floor].max
      return nil if @run_overrun_at && now - @run_overrun_at < @overrun_every

      @run_overrun_at = now
      quiet = format_duration(now - @last_progress)
      "index watcher: OVERRUN — #{@label} running #{format_duration(work)}, past #{OVERRUN_FACTOR}× its ledger " \
        "estimate (~#{format_duration(@estimate)}); still running, no kill — last progress #{quiet} ago " \
        "(writer pid #{@writer_pid})#{stall_clause}"
    end

    def stall_clause
      return "" unless @stall_kill

      "; the stall kill fires only after #{format_duration(@stall_kill)} with no progress at all"
    end

    def waiting_at_write_window?
      File.open(@heartbeat_path) { |f| f.gets.to_s.match?(WAITING_EVENT) }
    rescue Errno::ENOENT
      false
    end

    # Wait one sample on the stop pipe: "stop" = clean finish; EOF without
    # it = the pipe's owner died (falls through to the liveness probe).
    def stopped?(stop_reader)
      return false unless stop_reader.wait_readable(@sample)

      message = stop_reader.read_nonblock(16, exception: false)
      message.is_a?(String) && message.include?("stop")
    rescue EOFError
      false
    end

    # Seconds since the writer last freshened the heartbeat (wall clock on
    # both sides — File.mtime is wall time); since the watch began when the
    # file is gone.
    def tick_age(started)
      Time.now - File.mtime(@heartbeat_path)
    rescue Errno::ENOENT
      now - started
    end

    # The stall line quotes the last stage marker the watcher observed in
    # the heartbeat, and suspects an fts5 merge ONLY when that marker is an
    # index stage (INDEX_MARKER) — a quiet fetch or parse is named as
    # such, never misread as the engine grinding.
    def stall_line(age)
      lines = File.read(@heartbeat_path).lines.map(&:strip).reject(&:empty?)
      marker = stage_marker(lines.reverse.find { |line| line.match?(Heartbeat::MARKER) })
      "index watcher: no progress tick for #{format_duration(age)} — inside one statement " \
        "(#{@label}; writer pid #{@writer_pid}, state #{ProcessProbe.state(@writer_pid) || '?'}, " \
        "last: #{lines.first}); last stage marker: #{marker}#{merge_suspicion(marker)}#{stall_clause}"
    rescue Errno::ENOENT
      marker = stage_marker(nil)
      "index watcher: no progress tick for #{format_duration(age)} (#{@label}); " \
        "last stage marker: #{marker}#{merge_suspicion(marker)}#{stall_clause}"
    end

    # A quiet tick is due once ticks have been silent a whole window and
    # the last quiet (or stall) line is a window old — so a fresh silence
    # gets its first line one window in, and a long one a line per window.
    def quiet_due?(age, last_quiet)
      return false if @quiet_every.nil? || age < @quiet_every

      last_quiet.nil? || now - last_quiet >= @quiet_every
    end

    # The quiet tick's line: the stage marker the writer is inside, the
    # silence so far, the writer's process state and its last event.
    def quiet_line(age)
      lines = File.read(@heartbeat_path).lines.map(&:strip).reject(&:empty?)
      marker = stage_marker(lines.reverse.find { |line| line.match?(Heartbeat::MARKER) })
      "index watcher: still in #{marker} — no progress tick for #{format_duration(age)} " \
        "(#{@label}; writer pid #{@writer_pid}, state #{ProcessProbe.state(@writer_pid) || '?'}, last: #{lines.first})"
    rescue Errno::ENOENT
      "index watcher: still in #{stage_marker(nil)} — no progress tick for #{format_duration(age)} (#{@label})"
    end

    # A heartbeat marker as quoted: a stage's own label ("stage " dropped),
    # the run's opening kept whole; no marker at all = the run's label.
    def stage_marker(line)
      return "start #{@label}" if line.nil?

      line.delete_prefix("stage ")
    end

    def merge_suspicion(marker) = marker.match?(INDEX_MARKER) ? "; fts5 merge suspected" : ""

    # The one line a budgeted stage earns once it is still open at
    # OVERRUN_FACTOR × its estimate (floored), or nil — again every
    # +overrun_every+ while the same stage opening (keyed by the budget's
    # open epoch) stays open; wall clock on both sides.
    def overrun_line
      lines = File.read(@heartbeat_path).lines.map(&:strip)
      opened, seconds = lines.filter_map { |line| line.match(Heartbeat::BUDGET) }.last&.captures&.map(&:to_i)
      return nil if opened.nil?
      return nil if @overrun_announced == opened && now - @overrun_said < @overrun_every

      elapsed = Time.now.to_i - opened
      return nil if elapsed < [seconds * OVERRUN_FACTOR, @overrun_floor].max

      @overrun_announced = opened
      @overrun_said = now
      marker = stage_marker(lines.reverse.find { |line| line.match?(Heartbeat::MARKER) })
      "index watcher: OVERRUN — #{marker} open #{format_duration(elapsed)}, past #{OVERRUN_FACTOR}× its " \
        "ledger estimate (~#{format_duration(seconds)}); still running, no kill (#{@label}; writer pid " \
        "#{@writer_pid}, last tick #{format_duration(tick_age(now))} ago)"
    rescue Errno::ENOENT
      nil
    end

    def deadline!(waited = 0)
      excluded =
        waited >= 1 ? " — #{format_duration(waited)} queued at the catalog write window excluded from the clock" : ""
      say("index watcher: deadline #{format_duration(@deadline)} passed — " \
          "killing the writer (pid #{@writer_pid})#{excluded}")
      kill_writer!
      hygiene!
    end

    def writer_died!
      say("index watcher: writer (pid #{@writer_pid}) died without a clean finish — running the hygiene")
      hygiene!
    end

    # TERM first (a writer between statements exits through its ensure
    # path), KILL after the grace (a GVL-held statement never sees TERM).
    def kill_writer!
      signal(:TERM)
      return if dead_within?(@kill_grace)

      signal(:KILL)
      dead_within?(@kill_grace)
    end

    def signal(name)
      Process.kill(name, @writer_pid)
    rescue Errno::ESRCH
      nil
    end

    def dead_within?(seconds)
      deadline = now + seconds
      while now < deadline
        return true unless self.class.alive?(@writer_pid)

        sleep(0.05)
      end
      !self.class.alive?(@writer_pid)
    end

    # The work the writer's ensure-blocks never ran (class note).
    def hygiene!
      return say("index watcher: hygiene skipped — no fulltext at #{@fulltext_path}") unless
        File.file?(@fulltext_path)

      db = Store.connect_fulltext(@fulltext_path) # replays the engine-config intent journal
      Store::Indexer.checkpoint_wal!(db)
      # +slug+ is one slug, or a wave's array of them (index refresh A B…).
      slugs = Array(@slug)
      slugs.each { |slug| Store::Indexer.mark_slice_pending!(db, slug) }
      pending = ""
      unless slugs.empty?
        pending = ", slice#{'s' if slugs.size > 1} #{slugs.join(', ')} left pending — heal: " \
                  "#{self.class.heal_command(slugs)}"
      end
      say("index watcher: hygiene: engine config restored, WAL truncated#{pending}")
    ensure
      db&.disconnect
    end

    # To the terminal, or to +log_path+ — and to BOTH when +echo+ (a
    # command whose run log sits beside its terminal output: the rebuild's
    # Ops::RunLog file), log lines stamped like the run log's own.
    def say(line)
      warn(line) if @log_path.nil? || @echo
      return unless @log_path

      File.open(@log_path, "a") { |file| file.puts("#{Time.now.utc.strftime('%Y-%m-%d %H:%M:%S')}Z  #{line}") }
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
