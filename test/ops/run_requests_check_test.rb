# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/run_requests_check"

# The run-requests probe of `rake boards:check` (Nabu::Ops::RunRequestsCheck):
# a stale or hand-edited register, an asked request past its gate, an
# older record left behind — each a failure line.
class RunRequestsCheckTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  C = Nabu::Ops::RunRequestsCheck
  S = RunRequestSeed

  def setup
    @tmp = Dir.mktmpdir("run-requests-check")
    @local = File.join(@tmp, "local")
    @register = File.join(@tmp, "run-requests.md")
    @now = Time.utc(2026, 12, 23, 7, 0, 0)
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def gateway = A.new(dir: A.dir(@local), now: -> { @now }, register: @register)

  def check(register: @register)
    C.new(local_dir: @local, register: register, today: -> { Date.new(2026, 12, 23) }).run
  end

  # The register is the tool's render: a stale, hand-edited or missing
  # one is re-rendered by the check itself (nothing is lost — every line
  # comes from the cards) and said in a NOTE, never a failure.
  def test_a_stale_or_missing_register_is_re_rendered_by_the_check_and_noted
    S.ask!(gateway, kind: "load", scope: "skvr")
    report = check
    assert report.clean?, report.findings.join("\n")
    assert_empty report.notes
    File.write(@register, File.read(@register).sub("Rendered 2026-12-23", "Rendered 2026-12-24"))
    assert check.clean?, "the Rendered date line is ignored"
    fresh = File.read(@register)
    File.write(@register, "#{fresh}\nA line typed by hand.\n")
    report = check
    assert report.clean?, report.findings.join("\n")
    assert_equal 1, report.notes.size
    head = "run requests register: stale or hand-edited — re-rendered by the check (bin/nabu requests render): " \
           "register rendered: #{@register} "
    assert report.notes.first.start_with?(head), report.notes.first
    refute_includes File.read(@register), "A line typed by hand."
    assert_empty check.notes, "the next check finds it fresh"
    FileUtils.rm(@register)
    report = check
    assert report.clean?, "a missing register is rendered too"
    assert File.file?(@register)
  end

  # A render that cannot be written stays a finding.
  def test_a_register_the_check_cannot_write_stays_a_finding
    S.ask!(gateway, kind: "load", scope: "skvr")
    blocked = File.join(@tmp, "a-file", "run-requests.md")
    File.write(File.join(@tmp, "a-file"), "not a directory")
    report = check(register: blocked)
    assert_equal 1, report.findings.size
    head = "register stale or hand-edited: #{blocked} — bin/nabu requests render (the check could not re-render it: "
    assert report.findings.first.start_with?(head), report.findings.first
  end

  # A long job the loop started unasked since the gate draws on the phase
  # allowance, and the register says how much: the check renders it the
  # same way, so the register just written is clean.
  def test_a_register_rendered_with_allowance_used_is_clean
    require "json"
    require "nabu/ops/run_cards"
    runs = Nabu::Ops::RunCards.dir(@local)
    FileUtils.mkdir_p(runs)
    card = { "id" => "20261223T060000Z-sync-x-queued", "kind" => "sync", "scope" => "x", "pid" => 1,
             "state" => "finished", "queued_at" => "2026-12-23T06:00:00Z", "queued_by" => "loop",
             "started_at" => "2026-12-23T06:00:00Z", "heartbeat_at" => "2026-12-23T06:40:00Z",
             "finished_at" => "2026-12-23T06:40:00Z", "log" => "x.log", "price_seconds" => 2400.0,
             "price_note" => "a test price", "started_by" => "loop", "exit_status" => 0, "result" => "done",
             "heartbeat_every" => 60, "format" => 1 }
    File.write(File.join(runs, "#{card['id']}.json"), JSON.generate(card))
    S.ask!(gateway, kind: "load", scope: "skvr")
    assert_includes File.read(@register), "40m used"
    report = check
    assert report.clean?, report.findings.join("\n")
  end

  def test_an_asked_request_past_its_gate_is_named
    S.ask!(gateway, kind: "load", scope: "skvr")
    @now += 3600
    gateway.gate!
    assert check.clean?, "the gate expired it"
    FileUtils.mkdir_p(A.dir(@local))
    File.write(File.join(A.dir(@local), "gate.yml"), "at: '2026-12-24T00:00:00Z'\ntally_seconds: 0\n")
    S.ask!(gateway, kind: "load", scope: "erab")
    assert_includes check.findings, "asked past its gate: erab (asked 2026-12-23) — bin/nabu requests gate"
  end

  def test_an_old_shape_record_or_folder_fails_for_good
    S.ask!(gateway, kind: "load", scope: "skvr")
    FileUtils.mkdir_p(File.join(@local, "config", "run_approvals"))
    assert_includes check.findings,
                    "old-shape record: #{File.join(@local, 'config', 'run_approvals')} still exists — bin/nabu " \
                    "requests migrate"
    FileUtils.rm_rf(File.join(@local, "config", "run_approvals"))
    File.write(File.join(A.dir(@local), "old.yml"), "id: old\nname: old\nformat: 2\nruns: []\n")
    assert_match(/\Aold-shape record or unreadable card: .*old\.yml: format 2, not 3/, check.findings.first)
  end

  def test_no_register_path_skips_the_register_finding_with_a_note
    S.ask!(gateway, kind: "load", scope: "skvr")
    report = check(register: nil)
    assert report.clean?
    assert_equal ["run requests register: skipped: no register path set"], report.notes
    assert C.new(local_dir: File.join(@tmp, "nothing"), register: nil).run.clean?, "a public clone: nothing to say"
  end
end
