# frozen_string_literal: true

require "test_helper"

module Store
  # Nabu::Store::RebuildRuns — every rebuild (either flavor) is a
  # machine-visible run: a ledger row at START (mode, git sha, planned
  # stages, pid) whose completed_at is the run's LAST act. A killed run
  # leaves its row incomplete, and the readers say so (the 2026-11-09
  # rebuild died in its corpus reindex and left no trace a tool could read).
  class RebuildRunsTest < Minitest::Test
    include StoreTestDB

    RebuildRuns = Nabu::Store::RebuildRuns

    def setup
      @ledger = ledger_test_db
    end

    def dead_pid
      pid = Process.spawn("true")
      Process.wait(pid)
      pid
    end

    def start!(pid: Process.pid, mode: "full")
      RebuildRuns.start!(@ledger, mode: mode, planned_stages: %w[load fts_lemma cjk], git_sha: "abc123",
                                  pid: pid, at: Time.utc(2026, 11, 12, 1, 2, 3))
    end

    def test_start_records_the_run_before_any_work
      id = start!
      row = @ledger[RebuildRuns::TABLE].where(id: id).first
      assert_equal "full", row[:mode]
      assert_equal "abc123", row[:git_sha]
      assert_equal %w[load fts_lemma cjk], JSON.parse(row[:planned_stages])
      assert_equal Process.pid, row[:pid]
      assert_nil row[:completed_at], "incomplete until the run's last act"
    end

    def test_a_completed_run_needs_no_attention
      RebuildRuns.complete!(@ledger, start!)
      assert_nil RebuildRuns.attention(@ledger)
    end

    def test_a_dead_unfinished_run_reads_loudly
      start!(pid: dead_pid)
      line = RebuildRuns.attention(@ledger)
      assert_match(/rebuild \(full\) started 2026-11-12 01:02:03 UTC, never completed — the index may be partial/,
                   line)
    end

    def test_a_live_unfinished_run_reads_as_running_not_as_damage
      start!
      assert_match(/rebuild \(full\) RUNNING since 2026-11-12 01:02:03 UTC \(pid #{Process.pid}\)/,
                   RebuildRuns.attention(@ledger))
    end

    def test_a_failed_run_names_its_error
      RebuildRuns.fail!(@ledger, start!(pid: dead_pid), RuntimeError.new("index boom"))
      assert_match(/never completed \(failed: index boom\)/, RebuildRuns.attention(@ledger))
    end

    def test_only_the_latest_run_speaks
      start!(pid: dead_pid)
      RebuildRuns.complete!(@ledger, start!(mode: "incremental"))
      assert_nil RebuildRuns.attention(@ledger), "a later completed run supersedes the dead one"
    end

    def test_the_planned_stage_set_can_be_narrowed_after_the_sweep
      id = start!(mode: "incremental")
      RebuildRuns.plan!(@ledger, id, %w[replay:alpha index])
      assert_equal %w[replay:alpha index], JSON.parse(@ledger[RebuildRuns::TABLE].where(id: id).get(:planned_stages))
    end

    def test_a_ledger_without_the_table_reads_as_nothing_to_say
      assert_nil RebuildRuns.attention(nil)
      bare = Sequel.sqlite
      assert_nil RebuildRuns.attention(bare)
    ensure
      bare&.disconnect
    end

    # -- progress, reopen and resume --------------------------------------------

    def test_each_returned_stage_is_recorded_in_order
      id = start!
      RebuildRuns.done!(@ledger, id, "load:alpha")
      RebuildRuns.done!(@ledger, id, "loads")
      RebuildRuns.done!(@ledger, id, "timeline")
      assert_equal %w[load:alpha loads timeline], RebuildRuns.done_stages(@ledger, id)
    end

    def test_reopen_makes_a_completed_row_read_incomplete_with_its_reason
      id = start!(pid: dead_pid)
      RebuildRuns.complete!(@ledger, id)
      RebuildRuns.reopen!(@ledger, id, RuntimeError.new("shelf boom"), stage: "silver_lemmas_lat")
      row = @ledger[RebuildRuns::TABLE].where(id: id).first
      assert_nil row[:completed_at]
      assert_equal "failed in silver_lemmas_lat: shelf boom", row[:notes]
    end

    def test_a_run_that_failed_after_its_loads_says_it_can_be_resumed
      id = start!(pid: dead_pid)
      RebuildRuns.done!(@ledger, id, RebuildRuns::LOADS_DONE)
      RebuildRuns.done!(@ledger, id, "timeline")
      RebuildRuns.fail!(@ledger, id, RuntimeError.new("facets boom"), stage: "facets")
      line = RebuildRuns.attention(@ledger)
      assert_match(/⚠ rebuild \(full\) started 2026-11-12 01:02:03 UTC stopped in facets \(facets boom\); /, line)
      assert_match(/every stage before it is built — `nabu rebuild --resume` runs the rest/, line)
    end

    def test_resumable_names_the_row_when_the_loads_finished_and_the_code_is_the_same
      id = start!(pid: dead_pid)
      RebuildRuns.done!(@ledger, id, RebuildRuns::LOADS_DONE)
      RebuildRuns.fail!(@ledger, id, RuntimeError.new("verify failed"), stage: "verify")
      resumable = RebuildRuns.resumable(@ledger, code_revision: "abc123")
      assert_equal id, resumable.id
      assert_nil resumable.refusal
      assert_equal [RebuildRuns::LOADS_DONE], resumable.done
    end

    def test_resumable_refuses_with_one_line_reasons
      assert_match(/no full rebuild on record/, RebuildRuns.resumable(@ledger, code_revision: "abc123").refusal)

      RebuildRuns.complete!(@ledger, start!(pid: dead_pid))
      assert_match(/completed — nothing to resume/, RebuildRuns.resumable(@ledger, code_revision: "abc123").refusal)

      died_in_loads = start!(pid: dead_pid)
      RebuildRuns.done!(@ledger, died_in_loads, "load:alpha")
      assert_match(/stopped before every source was loaded/,
                   RebuildRuns.resumable(@ledger, code_revision: "abc123").refusal)

      RebuildRuns.done!(@ledger, died_in_loads, RebuildRuns::LOADS_DONE)
      assert_match(/code moved since it started \(abc123 → def456\)/,
                   RebuildRuns.resumable(@ledger, code_revision: "def456").refusal)

      start!
      assert_match(/still running \(pid #{Process.pid}\)/,
                   RebuildRuns.resumable(@ledger, code_revision: "abc123").refusal)
    end

    # With the derivation code's content digest on the row, a resume is
    # judged by it and not by the commit: a commit outside the digest
    # resumes; a change inside it refuses, saying what to do.
    def test_resumable_judges_by_the_derivation_digest_when_the_row_has_one
      id = RebuildRuns.start!(@ledger, mode: "full", planned_stages: [], git_sha: "abc123", pid: dead_pid,
                                       code_digest: "d1")
      RebuildRuns.done!(@ledger, id, RebuildRuns::LOADS_DONE)
      RebuildRuns.fail!(@ledger, id, RuntimeError.new("boom"), stage: "verify")

      assert_nil RebuildRuns.resumable(@ledger, code_revision: "def456", code_digest: "d1").refusal,
                 "a new commit outside the digest resumes"
      refusal = RebuildRuns.resumable(@ledger, code_revision: "abc123", code_digest: "d2").refusal
      assert_match(/the derivation code changed since the run started .* — put it back to resume, or run /,
                   refusal)
    end

    def test_resume_takes_the_row_over_and_keeps_what_is_done
      id = start!(pid: dead_pid)
      RebuildRuns.done!(@ledger, id, RebuildRuns::LOADS_DONE)
      RebuildRuns.fail!(@ledger, id, RuntimeError.new("boom"), stage: "verify")
      RebuildRuns.resume!(@ledger, id, pid: Process.pid)
      row = @ledger[RebuildRuns::TABLE].where(id: id).first
      assert_equal Process.pid, row[:pid]
      assert_nil row[:notes]
      assert_equal [RebuildRuns::LOADS_DONE], RebuildRuns.done_stages(@ledger, id)
      assert_match(/RUNNING since/, RebuildRuns.attention(@ledger))
    end

    def test_the_replay_rows_and_the_verdict_are_kept_on_the_row
      id = start!
      RebuildRuns.replay_runs!(@ledger, id, [4, 5])
      RebuildRuns.verdict!(@ledger, id, "verified: 9 pass, 1 warn, 0 fail, 0 skip")
      assert_equal [4, 5], RebuildRuns.replay_runs(@ledger, id)
      assert_equal "verified: 9 pass, 1 warn, 0 fail, 0 skip", @ledger[RebuildRuns::TABLE].where(id: id).get(:verdict)
    end
  end
end
