# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"
require "nabu/ops/run_approvals"

# The run approvals (Nabu::Ops::RunApprovals): the owner's written
# approvals of long runs the loop may start — one small YAML file each
# under local/config/run_approvals/, written only by this gateway. The
# limits are checked here (and by the runner's Guard while a run runs),
# never left to the starter's judgment.
class RunApprovalsTest < Minitest::Test
  A = Nabu::Ops::RunApprovals

  def setup
    @tmp = Dir.mktmpdir("run-approvals")
    @now = Time.utc(2026, 11, 29, 12, 0, 0)
    @alive = {}
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def approvals = A.new(dir: A.dir(File.join(@tmp, "local")), now: -> { @now }, alive: ->(pid) { @alive[pid] })

  def limits(**fields) = A::Limits.new(**fields)

  def approve(kind: "embed", scope: "corpus", words: "embed the core, up to ten hours", standing: false, **fields)
    approvals.approve!(kind: kind, scope: scope, limits: limits(**fields), words: words, price_seconds: 3600.0,
                       price_note: "ledger: encode", started_by: "owner", terminal: true, standing: standing)
  end

  # -- writing an approval ------------------------------------------------------

  def test_an_approval_is_its_own_small_file_carrying_the_owner_s_words_verbatim
    id = approve(hours: 10, words: "Embed the core — up to 10 h, no more.")
    assert_equal "20261129-embed-corpus", id
    path = File.join(@tmp, "local", "config", "run_approvals", "#{id}.yml")
    assert File.file?(path)
    approval = approvals.find(id)
    assert_equal ["embed", "corpus", 10.0, "Embed the core — up to 10 h, no more.", 3600.0, "ledger: encode"],
                 [approval.kind, approval.scope, approval.limits.hours, approval.words, approval.price_seconds,
                  approval.price_note]
    assert_equal "2026-11-29", approval.approved_on
    assert_empty approval.runs
    refute approval.revoked?
    assert_equal "#{id}-2", approve(hours: 5), "a second approval the same day never overwrites the first"
  end

  def test_the_loop_cannot_approve_or_revoke
    error = assert_raises(A::Refused) do
      approvals.approve!(kind: "embed", scope: "corpus", limits: limits(hours: 1), words: "x",
                         price_seconds: nil, price_note: nil, started_by: "loop")
    end
    assert_equal A::OWNER_ONLY, error.message
    id = approve(hours: 1)
    assert_equal A::OWNER_ONLY, assert_raises(A::Refused) { approvals.revoke!(id, started_by: "loop") }.message
    refute approvals.find(id).revoked?
  end

  def test_an_approval_needs_words_a_limit_and_limits_the_kind_can_meter
    assert_match(/needs the owner's words/, assert_raises(A::Refused) { approve(hours: 1, words: "  ") }.message)
    assert_match(/names no limit/, assert_raises(A::Refused) { approve }.message)
    assert_match(/a maintain run meters hours only — no passages limit/,
                 assert_raises(A::Refused) { approve(kind: "maintain", passages: 10) }.message)
    assert_match(/--hours must be positive/, assert_raises(A::Refused) { approve(hours: 0) }.message)
    assert_match(/a share needs its whole \(--of unembedded\)/,
                 assert_raises(A::Refused) { approve(share_percent: 10) }.message)
    assert_match(/embed measures the share of: unembedded \(not "everything"\)/,
                 assert_raises(A::Refused) { approve(share_percent: 10, share_of: "everything") }.message)
    assert_match(/lemma has no measurable whole for a share/,
                 assert_raises(A::Refused) do
                   approve(kind: "lemma", scope: "lat", share_percent: 5, share_of: "x")
                 end.message)
    assert_match(/--share must be a percent in \(0, 100\]/,
                 assert_raises(A::Refused) { approve(share_percent: 150, share_of: "unembedded") }.message)
    assert_match(/rebuild is not a kind the loop may be approved to start/,
                 assert_raises(A::Refused) { approve(kind: "rebuild", hours: 1) }.message)
  end

  # -- the limit forms -----------------------------------------------------------

  def test_absolute_limits_each_bound_their_own_meter
    id = approve(hours: 2, passages: 500, bytes: 1_000)
    budget = approvals.remaining(approvals.find(id))
    assert_equal [7200.0, 500, 1_000], [budget.seconds, budget.passages, budget.bytes]
    hours_only = approvals.remaining(approvals.find(approve(hours: 1)))
    assert_equal [3600.0, nil, nil], [hours_only.seconds, hours_only.passages, hours_only.bytes],
                 "a meter the approval does not limit stays unlimited (nil)"
  end

  def test_a_share_is_of_the_whole_measured_at_the_first_start_and_frozen_there
    id = approve(share_percent: 10, share_of: "unembedded")
    approval = approvals.find(id)
    assert approval.whole_unmeasured?
    error = assert_raises(A::Refused) { approvals.begin_run!(id, run_id: "r1", pid: 1) }
    assert_match(/the share's whole \(unembedded\) is not measured yet/, error.message)

    approvals.record_whole!(id, name: "unembedded", value: 12_345, run: "r1")
    approvals.record_whole!(id, name: "unembedded", value: 99_999, run: "r2")
    approval = approvals.find(id)
    assert_equal 12_345, approval.whole.value, "measured once, at the first start — a restart never re-measures it"
    assert_equal 1_234, approvals.remaining(approval).passages, "10% of 12,345, rounded down"
  end

  def test_with_both_forms_the_tighter_binds
    id = approve(passages: 1_000, share_percent: 10, share_of: "unembedded")
    approvals.record_whole!(id, name: "unembedded", value: 50_000, run: "r1")
    assert_equal 1_000, approvals.remaining(approvals.find(id)).passages, "the absolute is tighter"

    id = approve(passages: 1_000, share_percent: 10, share_of: "unembedded")
    approvals.record_whole!(id, name: "unembedded", value: 5_000, run: "r1")
    assert_equal 500, approvals.remaining(approvals.find(id)).passages, "the share is tighter"
  end

  # -- consumption across restarts ----------------------------------------------

  def test_consumption_sums_across_runs_so_restarts_never_add_up_past_the_approval
    id = approve(hours: 2, passages: 1_000, bytes: 10_000)
    @alive[11] = true
    allotted = approvals.begin_run!(id, run_id: "r1", pid: 11, size: -> { 100 })
    assert_equal [7200.0, 1_000, 10_000], [allotted.seconds, allotted.passages, allotted.bytes]
    approvals.end_run!(id, run_id: "r1", ending: "stopped", seconds: 1800, bytes: 4_000, passages: 300)

    second = approvals.begin_run!(id, run_id: "r2", pid: 12)
    assert_equal [5400.0, 700, 6_000], [second.seconds, second.passages, second.bytes]
    assert_equal %w[r1 r2], approvals.find(id).runs.map(&:id), "the approval names every run started under it"
  end

  def test_a_died_run_is_charged_conservatively_at_the_next_start
    id = approve(hours: 2, passages: 1_000, bytes: 10_000)
    @alive[11] = true
    approvals.begin_run!(id, run_id: "r1", pid: 11, size: -> { 100 })
    approvals.progress!(id, run_id: "r1", seconds: 600, bytes: 200)
    @alive[11] = false

    used = approvals.consumed(approvals.find(id), size_now: 2_100)
    assert_equal 600.0 + A::TICK, used.seconds, "its last recorded time plus one progress interval"
    assert_equal 1_000, used.passages, "a run whose count is unknown is charged its whole passages allotment"
    assert_equal 2_000, used.bytes, "the store's growth since its start, when larger than its last record"
    error = assert_raises(A::Refused) { approvals.begin_run!(id, run_id: "r2", pid: 12, size: -> { 2_100 }) }
    assert_equal "approval #{id}: its passages limit is spent (1,000 of 1,000)", error.message

    timed = approve(hours: 2, bytes: 10_000)
    @alive[21] = true
    approvals.begin_run!(timed, run_id: "t1", pid: 21, size: -> { 100 })
    @alive[21] = false
    budget = approvals.begin_run!(timed, run_id: "t2", pid: 22, size: -> { 600 })
    assert_equal [7200.0 - A::TICK, 9_500], [budget.seconds, budget.bytes]
    assert_equal %w[died], approvals.find(timed).runs.filter_map(&:ending), "the died run is settled at the restart"
  end

  def test_a_begin_refuses_beside_a_live_sibling_a_spent_limit_or_a_revoked_approval
    id = approve(hours: 1)
    @alive[11] = true
    approvals.begin_run!(id, run_id: "r1", pid: 11)
    assert_match(/approval #{id} already has a live run \(r1, pid 11\)/,
                 assert_raises(A::Refused) { approvals.begin_run!(id, run_id: "r2", pid: 12) }.message)
    approvals.end_run!(id, run_id: "r1", ending: "stopped", seconds: 3600, bytes: nil, passages: nil)
    assert_match(/its hours limit is spent \(1h of 1h\)/,
                 assert_raises(A::Refused) { approvals.begin_run!(id, run_id: "r2", pid: 12) }.message)

    other = approve(hours: 1)
    approvals.revoke!(other, started_by: "owner")
    assert_match(/approval #{other} was revoked on 2026-11-29/,
                 assert_raises(A::Refused) { approvals.begin_run!(other, run_id: "r3", pid: 13) }.message)
  end

  # -- matching and revoking ------------------------------------------------------

  def test_matching_is_exact_on_kind_and_scope_and_skips_revoked_approvals
    old = approve(hours: 1)
    @now += 60
    newer = approve(hours: 2)
    approve(kind: "lemma", scope: "lat", hours: 1)
    assert_equal [newer, old], approvals.matching(kind: "embed", scope: "corpus").map(&:id), "newest first"
    assert_empty approvals.matching(kind: "embed", scope: "core")
    approvals.revoke!(newer, started_by: "owner")
    assert_equal [old], approvals.matching(kind: "embed", scope: "corpus").map(&:id)
    assert_match(/already revoked/, assert_raises(A::Refused) { approvals.revoke!(newer, started_by: "owner") }.message)
    assert_equal 3, approvals.all.size
  end

  def test_find_by_unique_prefix_and_the_example_file_format
    id = approve(hours: 10, share_percent: 10, share_of: "unembedded")
    assert_equal id, approvals.find(id[0, 14]).id
    text = File.read(approvals.find(id).path)
    assert_match(/^kind: embed$/, text)
    assert_match(/^words: embed the core, up to ten hours$/, text)
    assert_match(/^  share_percent: 10.0$/, text)
    assert_match(/^  share_of: unembedded$/, text)
  end

  # -- the runtime guard ------------------------------------------------------------

  def test_the_guard_stops_at_the_hours_allotment_and_records_the_run_s_consumption
    id = approve(hours: 1)
    clock = [0.0]
    guard = A::Guard.begin!(approvals: approvals, approval_id: id, run_id: "r1", pid: 11, clock: -> { clock.first })
    assert_nil guard.check
    clock[0] = 3599.0
    assert_nil guard.check
    clock[0] = 3600.0
    assert_equal "limit reached — hours: this run's 1h under approval #{id} is spent", guard.check
    guard.finish!(ending: "stopped")
    entry = approvals.find(id).runs.first
    assert_equal ["stopped", 3600.0], [entry.ending, entry.spent_seconds]
  end

  def test_the_guard_stops_at_the_bytes_allotment_and_on_revocation
    id = approve(bytes: 1_000, hours: 10)
    size = [5_000]
    clock = [0.0]
    guard = A::Guard.begin!(approvals: approvals, approval_id: id, run_id: "r1", pid: 11,
                            size: -> { size.first }, clock: -> { clock.first })
    size[0] = 6_500
    assert_nil guard.check, "bytes are sampled once per progress interval"
    clock[0] = A::TICK.to_f
    assert_equal "limit reached — bytes: +1500 of this run's 1000 under approval #{id}", guard.check

    other = approve(hours: 10)
    clock[0] = 0.0
    guard = A::Guard.begin!(approvals: approvals, approval_id: other, run_id: "r2", pid: 12, clock: -> { clock.first })
    approvals.revoke!(other, started_by: "owner")
    clock[0] = A::TICK.to_f
    assert_equal "approval #{other} was revoked — the run stops", guard.check
  end

  def test_the_guard_names_a_reached_passages_allotment
    id = approve(passages: 40)
    guard = A::Guard.begin!(approvals: approvals, approval_id: id, run_id: "r1", pid: 11, clock: -> { 0.0 })
    assert_equal 40, guard.passages
    assert_nil guard.passages_reason(39)
    assert_equal "limit reached — passages: 40 of this run's 40 under approval #{id}", guard.passages_reason(40)
    guard.finish!(ending: "stopped", passages: 40)
    assert_equal 40, approvals.find(id).runs.first.passages
  end

  # A copy carried to another box: the open run belongs to a process on
  # the origin box — closed "carried", pid stripped, charged like a died
  # run; the terms and earlier consumption travel unchanged.
  def test_carrying_a_copy_closes_its_open_runs_and_keeps_the_terms
    id = approve(kind: "crawl", scope: "e-rara", hours: 10, words: "crawl e-rara, ten hours")
    @alive[11] = true
    approvals.begin_run!(id, run_id: "r1", pid: 11)
    approvals.progress!(id, run_id: "r1", seconds: 1800, bytes: nil)

    assert_equal [id], approvals.carry_open_runs!
    entry = approvals.find(id).runs.first
    assert_nil entry.pid
    assert_equal "carried", entry.ending
    assert_equal 1800 + A::TICK, entry.spent_seconds
    assert_equal entry.started_at + 1800 + A::TICK, entry.ended_at
    approval = approvals.find(id)
    assert_equal ["crawl", "e-rara", 10.0, "crawl e-rara, ten hours"],
                 [approval.kind, approval.scope, approval.limits.hours, approval.words]

    bytes = File.read(approval.path)
    assert_empty approvals.carry_open_runs!, "nothing open: nothing rewritten"
    assert_equal bytes, File.read(approval.path)
  end

  # -- requests, answers and closing (format 2) -----------------------------------

  def request(kind: "load", scope: "wellcome", why: "the crawl added 400 payloads", **fields)
    approvals.request!(kind: kind, scope: scope, limits: limits(**fields), why: why, price_seconds: 1800.0,
                       price_note: "ledger: load", terminal: false)
  end

  def test_a_loop_request_is_numbered_and_a_second_for_the_same_run_is_the_standing_one
    first, fresh = request(hours: 2)
    assert fresh
    assert_equal [1, "waiting", "load", "wellcome", 2.0, "the crawl added 400 payloads", 1800.0],
                 [first.number, first.state, first.kind, first.scope, first.asked.hours, first.why,
                  first.price_seconds]
    assert_equal ["loop", false, @now], [first.origin.by, first.origin.terminal, first.origin.at]
    assert_equal "the loop (no terminal) 2026-11-29", first.origin.describe
    again, fresh = request(hours: 5, why: "asked twice")
    refute fresh
    assert_equal 1, again.number, "one waiting request per kind and scope"
    second, = request(kind: "crawl", scope: "e-rara", hours: 10)
    assert_equal 2, second.number, "numbers are small and sequential"
    assert_equal second.id, approvals.find("2").id, "a number finds its record"
    assert_empty approvals.matching(kind: "load", scope: "wellcome"), "a waiting request admits no run"
    assert_match(/a request gives its one line of reason/,
                 assert_raises(A::Refused) { request(hours: 1, why: " ") }.message)
    assert_match(/names no limit/, assert_raises(A::Refused) { request(kind: "crawl", scope: "x") }.message)
  end

  def test_yes_puts_a_request_in_force_with_the_asked_or_the_owner_s_limit
    record, = request(hours: 2)
    error = assert_raises(A::Refused) { approvals.answer_yes!(record.number.to_s, started_by: "loop", terminal: false) }
    assert_equal A::OWNER_ONLY, error.message
    approved = approvals.answer_yes!("1", started_by: "owner", terminal: true, limits: limits(hours: 5),
                                          words: "yes 1 --hours 5")
    assert_equal ["in force", 5.0, 2.0, false, "yes 1 --hours 5"],
                 [approved.state, approved.limits.hours, approved.asked.hours, approved.standing?, approved.words]
    assert_equal %w[yes owner], approved.answer.values_at("verb", "by")
    assert approved.answer["terminal"]
    assert_equal [approved.id], approvals.matching(kind: "load", scope: "wellcome").map(&:id)
    assert_match(/approval 1 is in force — only a waiting request is answered yes/,
                 assert_raises(A::Refused) { approvals.answer_yes!("1", started_by: "owner", terminal: true) }.message)

    asked, = request(kind: "crawl", scope: "e-rara", hours: 10)
    standing = approvals.answer_yes!(asked.number.to_s, started_by: "owner", terminal: true, standing: true)
    assert_equal [10.0, true], [standing.limits.hours, standing.standing?]
  end

  def test_no_refuses_a_waiting_request_and_cancels_an_approval_in_force_stopping_its_run
    waiting, = request(hours: 2)
    refused, verb = approvals.answer_no!(waiting.number.to_s, started_by: "owner", terminal: true)
    assert_equal [:refused, "refused"], [verb, refused.state]
    assert_match(/request 1 is already refused/,
                 assert_raises(A::Refused) { approvals.answer_no!("1", started_by: "owner", terminal: true) }.message)

    id = approve(kind: "crawl", scope: "e-rara", hours: 10)
    number = approvals.find(id).number
    clock = [0.0]
    guard = A::Guard.begin!(approvals: approvals, approval_id: id, run_id: "r1", pid: 11, clock: -> { clock.first })
    error = assert_raises(A::Refused) { approvals.answer_no!(number.to_s, started_by: "loop", terminal: false) }
    assert_equal A::OWNER_ONLY, error.message
    cancelled, verb = approvals.answer_no!(number.to_s, started_by: "owner", terminal: true)
    assert_equal [:cancelled, "closed", "cancelled"], [verb, cancelled.state, cancelled.closed_reason]
    clock[0] = A::TICK.to_f
    assert_equal "approval #{id} was closed (cancelled by the owner (no #{number})) — the run stops", guard.check
    assert_empty approvals.matching(kind: "crawl", scope: "e-rara")
  end

  def test_the_loop_hands_an_approval_back_and_cannot_hand_back_what_is_not_in_force
    id = approve(hours: 3)
    number = approvals.find(id).number.to_s
    released = approvals.release!(number, started_by: "loop", terminal: false)
    assert_equal ["closed", "released", "handed back by the loop (runs release #{number})"],
                 [released.state, released.closed_reason, released.closing]
    assert_match(/approval #{number} is closed — only an approval in force is handed back/,
                 assert_raises(A::Refused) { approvals.release!(number, started_by: "loop", terminal: false) }.message)
    assert_match(/approval #{number} was closed on 2026-11-29: handed back/,
                 assert_raises(A::Refused) { approvals.begin_run!(id, run_id: "r1", pid: 11) }.message)
  end

  def test_an_approval_closes_by_itself_when_its_limit_is_spent_or_its_job_is_finished
    spent = approve(hours: 1)
    approvals.begin_run!(spent, run_id: "r1", pid: 11)
    approvals.end_run!(spent, run_id: "r1", ending: "stopped", seconds: 3600, bytes: nil, passages: nil)
    closed = approvals.find(spent)
    assert_equal ["closed", "spent", "its hours limit is spent (1h of 1h)"],
                 [closed.state, closed.closed_reason, closed.closing]

    done = approve(kind: "load", scope: "alpha", hours: 2)
    approvals.begin_run!(done, run_id: "r2", pid: 12)
    approvals.end_run!(done, run_id: "r2", ending: "finished", seconds: 60, bytes: nil, passages: nil,
                             finished: "the load ended succeeded with no backlog")
    assert_equal(["finished", "its job finished: the load ended succeeded with no backlog"],
                 approvals.find(done).then { |a| [a.closed_reason, a.closing] })

    open = approve(kind: "load", scope: "beta", hours: 2)
    approvals.begin_run!(open, run_id: "r3", pid: 13)
    approvals.end_run!(open, run_id: "r3", ending: "finished", seconds: 60, bytes: nil, passages: nil)
    assert approvals.find(open).in_force?, "a run that does not say its job finished leaves it in force"

    standing = approve(kind: "crawl", scope: "gamma", hours: 5, standing: true)
    approvals.begin_run!(standing, run_id: "r4", pid: 14)
    approvals.end_run!(standing, run_id: "r4", ending: "finished", seconds: 60, bytes: nil, passages: nil,
                                 finished: "the crawl reported its cone exhausted")
    assert approvals.find(standing).in_force?, "a standing approval does not close on a finished job"
  end

  def test_a_died_run_s_spent_limit_closes_the_approval_at_the_next_begin
    id = approve(hours: 1)
    approvals.begin_run!(id, run_id: "r1", pid: 11)
    approvals.progress!(id, run_id: "r1", seconds: 3600, bytes: nil)
    error = assert_raises(A::Refused) { approvals.begin_run!(id, run_id: "r2", pid: 12) }
    assert_match(/its hours limit is spent/, error.message)
    assert_equal(%w[closed spent], approvals.find(id).then { |a| [a.state, a.closed_reason] })
  end

  # Approvals written before requests existed (format 1) keep working:
  # read as approvals in force carried over, numbered in date order; the
  # next write rewrites them as format 2 with those numbers.
  def test_format_one_files_are_carried_over_numbered_in_date_order
    dir = A.dir(File.join(@tmp, "local"))
    FileUtils.mkdir_p(dir)
    { "20261207-crawl-wellcome" => "2026-12-07T10:00:00Z", "20261201-load-e-rara" => "2026-12-01T09:00:00Z" }
      .each do |id, at|
        kind, scope = id.split("-", 3).drop(1)
        File.write(File.join(dir, "#{id}.yml"), YAML.dump(
                                                  "id" => id, "kind" => kind, "scope" => scope,
                                                  "limits" => { "hours" => 2.0 }, "price_seconds" => nil,
                                                  "price_note" => "unpriced", "words" => "go", "approved_at" => at,
                                                  "revoked_at" => nil, "whole" => nil, "runs" => [], "format" => 1
                                                ))
      end
    read = approvals.all.to_h { |a| [a.id, a] }
    assert_equal [1, 2], [read["20261201-load-e-rara"].number, read["20261207-crawl-wellcome"].number]
    carried = read["20261201-load-e-rara"]
    assert_equal ["in force", true, 1, "owner"], [carried.state, carried.carried?, carried.format, carried.origin.by]
    assert_nil carried.origin.terminal
    assert_equal "the owner (terminal not recorded) 2026-12-01", carried.origin.describe

    record, = request(hours: 1)
    assert_equal 3, record.number, "a new number follows the carried ones"
    text = File.read(File.join(dir, "20261207-crawl-wellcome.yml"))
    assert_match(/^format: 2$/, text)
    assert_match(/^number: 2$/, text)
    assert_match(/^  carried: true$/, text)
    assert_equal [1, 2, 3], approvals.all.map(&:number).sort
  end

  # One unreadable file never blocks the writes of the others (a live
  # run's progress write takes the same lock); the reader still names it.
  def test_an_unreadable_file_blocks_no_write_of_another
    id = approve(hours: 2)
    approvals.begin_run!(id, run_id: "r1", pid: 11)
    File.write(File.join(A.dir(File.join(@tmp, "local")), "broken.yml"), "- just\n- a list\n")
    approvals.progress!(id, run_id: "r1", seconds: 60, bytes: nil)
    approvals.end_run!(id, run_id: "r1", ending: "stopped", seconds: 120, bytes: nil, passages: nil)
    assert_equal 120.0, A.new(dir: A.dir(File.join(@tmp, "local"))).find(id).runs.first.spent_seconds
    assert_match(/broken\.yml: not a mapping/, assert_raises(A::Error) { approvals.all }.message)
  end

  def test_the_read_marker_is_the_owner_s_last_look
    assert_nil approvals.read_mark
    approvals.mark_read!
    assert_equal @now, approvals.read_mark
    assert_equal 0, approvals.all.size, "the marker is no record"
  end
end
