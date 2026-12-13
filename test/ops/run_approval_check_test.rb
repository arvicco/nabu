# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/run_approval_check"

# The idle-approval probe of `rake boards:check` (Nabu::Ops::RunApprovalCheck):
# an approval in force under which no run ever started, for a scope that
# is not complete, is owed work — one NOTE line each, never a failure.
class RunApprovalCheckTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  C = Nabu::Ops::RunApprovalCheck

  def setup
    @tmp = Dir.mktmpdir("run-approval-check")
    @local = File.join(@tmp, "local")
    @now = Time.utc(2026, 12, 13, 12, 0, 0)
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def approvals = A.new(dir: A.dir(@local), now: -> { @now }, alive: ->(_pid) { false })

  def approve(kind, scope, hours: 2)
    approvals.approve!(kind: kind, scope: scope, limits: A::Limits.new(hours: hours), words: "go ahead",
                       price_seconds: 600.0, price_note: "ledger", started_by: "owner")
  end

  def check(complete: ->(_kind, _scope) { false }) = C.new(local_dir: @local, complete: complete).run

  def test_an_idle_approval_in_force_is_one_note
    id = approve("crawl", "hawramani-lexicon")
    report = check
    assert_equal ["run approval #{id} (crawl hawramani-lexicon) is in force and no run has started under it"],
                 report.notes
  end

  def test_an_approval_with_a_run_a_revoked_one_and_a_complete_scope_are_silent
    started = approve("crawl", "wellcome")
    approvals.begin_run!(started, run_id: "r1", pid: 4242)
    revoked = approve("load", "tlhdig")
    approvals.revoke!(revoked, started_by: "owner")
    approve("crawl", "arak29-bible")
    idle = approve("embed", "corpus")

    complete = ->(kind, scope) { kind == "crawl" && scope == "arak29-bible" }
    assert_equal ["run approval #{idle} (embed corpus) is in force and no run has started under it"],
                 check(complete: complete).notes
  end

  def test_a_box_without_approvals_prints_nothing
    report = check
    assert_empty report.notes
    assert report.skipped
  end

  def test_an_unreadable_approval_is_a_note_never_a_raise
    FileUtils.mkdir_p(A.dir(@local))
    File.write(File.join(A.dir(@local), "broken.yml"), "- just\n- a list\n")
    notes = check.notes
    assert_equal 1, notes.size
    assert_match(/\Arun approvals unreadable: /, notes.first)
  end
end
