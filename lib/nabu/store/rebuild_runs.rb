# frozen_string_literal: true

require "json"
require "time"

module Nabu
  module Store
    # Rebuild runs as machine-visible ledger rows (ledger migration 014).
    #
    # Why: the 2026-11-09 rebuild died inside its corpus reindex after
    # eight hours, and the only traces it left were per-source load rows
    # and an index that looked whole to every reader. The stage timings,
    # held in memory until a successful end, were lost with it. A rebuild
    # now opens its row FIRST (mode, the code revision it runs, the planned
    # stage set, its pid) and stamps completed_at as its LAST act — so an
    # unfinished run is a fact in the ledger, and #attention turns it into
    # the one loud line `nabu status` and `nabu index doctor` print.
    #
    # Only the LATEST run speaks: a later completed run supersedes a dead
    # one (whatever the dead run left partial, the later run re-derived).
    # A row without completed_at reads three ways: its pid alive → still
    # RUNNING (a fact, not damage); a recorded error → failed; otherwise
    # the process died mid-run — "never completed, the index may be
    # partial". The pid probe is local (Nabu::ProcessProbe): the ledger is a
    # per-box file, so a pid always names a process on this box; a
    # recycled pid can only make a dead run read as running (the
    # conservative error, never a false alarm).
    #
    # Reader convention (StageTimings'): a nil or pre-014 ledger has
    # nothing to say, and the writers decline silently there.
    #
    # == Progress, reopen and resume (ledger migration 020)
    #
    # Every stage that returns is appended to the row's +done_stages+, the
    # full run's per-source replay rows are kept in +replay_runs+, and the
    # verification stage's line in +verdict+. A full run that failed AFTER
    # its loads (LOADS_DONE recorded) left a library whose every done
    # stage stands: #resumable names it, `nabu rebuild --resume` takes
    # the row over (#resume!) and runs only the stages not yet done. A
    # run that failed inside its loads is not resumable — a half-replayed
    # source cannot be continued — and the drop-first run is the way on.
    # #reopen! is the one way a completed row reads incomplete again.
    module RebuildRuns
      TABLE = :rebuild_runs

      # The marker a full run records once every source's replay and stamp
      # returned: the point from which a failed run can be resumed.
      LOADS_DONE = "loads"

      # What #resumable answers: the row (+id+, its +done+ stages, the
      # +stage+ it failed in) or a one-line +refusal+.
      Resumable = Data.define(:id, :done, :refusal)

      module_function

      # Open the run's row; returns its id (nil on a pre-014 ledger).
      # +code_digest+: the content digest of the derivation code the run
      # starts on (Ops::StampTouch#content_digest; ledger 021), what a
      # resume is judged by.
      def start!(ledger, mode:, planned_stages:, git_sha: code_revision, pid: Process.pid, at: Time.now,
                 code_digest: nil)
        return nil unless table?(ledger)

        row = { mode: mode, started_at: at.utc.iso8601, git_sha: git_sha, pid: pid,
                planned_stages: JSON.generate(Array(planned_stages)) }
        row[:code_digest] = code_digest if code_digest && ledger[TABLE].columns.include?(:code_digest)
        ledger[TABLE].insert(row)
      end

      # Narrow the planned set once it is known (the incremental sweep).
      def plan!(ledger, id, planned_stages)
        return if id.nil?

        ledger[TABLE].where(id: id).update(planned_stages: JSON.generate(Array(planned_stages)))
      end

      # The run's LAST act.
      def complete!(ledger, id, at: Time.now)
        return if id.nil?

        ledger[TABLE].where(id: id).update(completed_at: at.utc.iso8601)
      end

      # A raised run: the error on the row, completed_at stays NULL — the
      # run did not complete, and the row must keep saying so. +stage+
      # names the stage that raised (the line a resume is read by).
      def fail!(ledger, id, error, stage: nil)
        return if id.nil?

        where = stage ? "failed in #{stage}" : "failed"
        ledger[TABLE].where(id: id).update(notes: "#{where}: #{error.message.lines.first.to_s.strip}")
      end

      # A stage failed after the row was stamped complete: the row reads
      # incomplete again, with the error.
      def reopen!(ledger, id, error, stage: nil)
        return if id.nil?

        ledger[TABLE].where(id: id).update(completed_at: nil)
        fail!(ledger, id, error, stage: stage)
      end

      # -- progress (ledger 020) ------------------------------------------------

      # Record one returned stage.
      def done!(ledger, id, stage)
        return if id.nil? || !progress?(ledger)

        done = done_stages(ledger, id)
        ledger[TABLE].where(id: id).update(done_stages: JSON.generate(done + [stage.to_s]))
      end

      def done_stages(ledger, id)
        list(ledger, id, :done_stages)
      end

      def replay_runs!(ledger, id, run_ids)
        return if id.nil? || !progress?(ledger)

        ledger[TABLE].where(id: id).update(replay_runs: JSON.generate(Array(run_ids).compact))
      end

      def replay_runs(ledger, id)
        list(ledger, id, :replay_runs)
      end

      def verdict!(ledger, id, line)
        return if id.nil? || !progress?(ledger)

        ledger[TABLE].where(id: id).update(verdict: line)
      end

      # The latest full run, when a resume can continue it; else the
      # one-line reason it cannot.
      # +code_digest+: the derivation code's content digest now. When the
      # row recorded one, the resume is judged by it alone (a commit
      # outside the digest resumes); else by the commit.
      def resumable(ledger, code_revision: self.code_revision, code_digest: nil)
        refuse = ->(reason) { Resumable.new(id: nil, done: [], refusal: reason) }
        return refuse.call("the ledger has no rebuild record") unless progress?(ledger)

        row = ledger[TABLE].where(mode: "full").order(Sequel.desc(:id)).first
        return refuse.call("no full rebuild on record") if row.nil?
        return refuse.call("the latest full rebuild completed — nothing to resume") if row[:completed_at]
        if row[:notes].nil? && alive?(row[:pid])
          return refuse.call("the latest full rebuild is still running (pid #{row[:pid]})")
        end

        done = parse(row[:done_stages])
        unless done.include?(LOADS_DONE)
          return refuse.call("the latest full rebuild stopped before every source was loaded — a half-replayed " \
                             "source cannot be continued; run `nabu rebuild`")
        end
        if code_digest && row[:code_digest]
          return Resumable.new(id: row[:id], done: done, refusal: nil) if code_digest == row[:code_digest]

          return refuse.call("the derivation code changed since the run started (a file the stamps digest " \
                             "differs) — put it back to resume, or run `nabu rebuild` to build on the new code")
        end
        if code_revision && row[:git_sha] && code_revision != row[:git_sha]
          return refuse.call("the code moved since it started (#{row[:git_sha].to_s[0, 10]} → " \
                             "#{code_revision.to_s[0, 10]}) — its stages would mix two versions; run `nabu rebuild`")
        end

        Resumable.new(id: row[:id], done: done, refusal: nil)
      end

      # A resumed run takes the row over: its pid, the error cleared, the
      # done stages kept.
      def resume!(ledger, id, pid: Process.pid)
        return if id.nil?

        ledger[TABLE].where(id: id).update(pid: pid, notes: nil, completed_at: nil)
      end

      # The one line an unfinished latest run earns, or nil. A damage line
      # (died, failed) carries the "⚠ " lead; a live run's line does not.
      def attention(ledger)
        return nil unless table?(ledger)

        row = ledger[TABLE].order(Sequel.desc(:id)).first
        return nil if row.nil? || row[:completed_at]

        started = stamp(row[:started_at])
        if row[:notes].nil? && alive?(row[:pid])
          return "rebuild (#{row[:mode]}) RUNNING since #{started} (pid #{row[:pid]})"
        end

        resumable = resume_line(row)
        return resumable if resumable

        failed = row[:notes] ? " (#{row[:notes]})" : ""
        "⚠ rebuild (#{row[:mode]}) started #{started}, never completed#{failed} — the index may be partial"
      end

      # A full run that failed after its loads: which stage stopped it,
      # and that a resume runs the rest. nil for every other row.
      def resume_line(row)
        return nil unless row[:mode] == "full" && row.key?(:done_stages)
        return nil unless parse(row[:done_stages]).include?(LOADS_DONE)

        stage, error = row[:notes].to_s.match(/\Afailed in (\S+): (.*)\z/m)&.captures
        return nil if stage.nil?

        "⚠ rebuild (full) started #{stamp(row[:started_at])} stopped in #{stage} (#{error}); every stage " \
          "before it is built — `nabu rebuild --resume` runs the rest"
      end

      # The run-health lines `nabu status` and `nabu index doctor` print:
      # the dead-row sweep first (RunRecorder.sweep_dead! — it WRITES: a
      # "running" row whose process is gone closes "abandoned" at this
      # read), then the latest rebuild run's attention line. Empty when
      # there is nothing to say; a nil ledger has nothing to say.
      def health_lines(ledger)
        return [] if ledger.nil?

        closed = RunRecorder.sweep_dead!
        lines = []
        lines << "closed #{closed.size} dead run row(s) \"abandoned\" (their process is gone)" if closed.any?
        lines << attention(ledger)
        lines.compact
      end

      def alive?(pid) = ProcessProbe.alive?(pid)

      def stamp(iso) = Time.iso8601(iso.to_s).utc.strftime("%Y-%m-%d %H:%M:%S UTC")

      # The code revision the run executes (the repository HEAD), nil
      # outside a git checkout. Read once at start, before any work.
      def code_revision
        Shell.run("git", "-C", File.expand_path("../../..", __dir__), "rev-parse", "HEAD").strip
      rescue Shell::Error
        nil
      end

      def table?(ledger)
        !ledger.nil? && ledger.table_exists?(TABLE)
      end

      # A ledger at migration 020 or later.
      def progress?(ledger)
        table?(ledger) && ledger[TABLE].columns.include?(:done_stages)
      end

      def list(ledger, id, column)
        return [] if id.nil? || !progress?(ledger)

        parse(ledger[TABLE].where(id: id).get(column))
      end

      def parse(json)
        json.to_s.empty? ? [] : Array(JSON.parse(json.to_s))
      rescue JSON::ParserError
        []
      end
    end
  end
end
