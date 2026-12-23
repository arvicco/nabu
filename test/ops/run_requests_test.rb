# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/run_requests"

# The one list of run requests and approvals (Nabu::Ops::RunRequests):
# three headings, each record saying where it came from; and the
# carry-over report of what the closing rule would close, writing nothing.
class RunRequestsTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  R = Nabu::Ops::RunRequests

  def setup
    @tmp = Dir.mktmpdir("run-requests")
    @now = Time.utc(2026, 12, 23, 12, 0, 0)
    @local = File.join(@tmp, "local")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def approvals = A.new(dir: A.dir(@local), now: -> { @now }, alive: ->(_pid) { false })

  def cards = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(@local), now: -> { @now }, alive: ->(_) { false })

  def approve(kind, scope, hours: 2, standing: false)
    approvals.approve!(kind: kind, scope: scope, limits: A::Limits.new(hours: hours), words: "go ahead",
                       price_seconds: nil, price_note: nil, started_by: "owner", terminal: true, standing: standing)
  end

  def request(kind, scope)
    approvals.request!(kind: kind, scope: scope, limits: A::Limits.new(hours: 1), why: "owed work",
                       price_seconds: 600.0, price_note: "ledger: load", terminal: false).first
  end

  # A run under +id+ that ended as its card says.
  def ran(id, state:, exit_status:, seconds: 60)
    card = cards.start!(kind: approvals.find(id).kind, scope: approvals.find(id).scope, pid: 4242,
                        started_by: "loop", approval: id)
    cards.finish!(card, state: state, exit_status: exit_status, result: "r")
    approvals.begin_run!(id, run_id: card, pid: 4242)
    approvals.end_run!(id, run_id: card, ending: state, seconds: seconds, bytes: nil, passages: nil)
    card
  end

  def test_three_headings_each_record_saying_where_it_came_from
    asked = request("load", "wellcome")
    force = approve("crawl", "e-rara", standing: true)
    gone = approve("load", "beta")
    approvals.answer_no!(approvals.find(gone).number.to_s, started_by: "owner", terminal: true)

    lines = R.new(approvals: approvals).lines
    assert_equal "waiting for the owner's answer: 1", lines[0]
    assert_equal "  #{asked.number}  load wellcome — asks up to 1h elapsed; price ~10m (ledger: load)", lines[1]
    assert_equal "      asked by the loop (no terminal) 2026-12-23: \"owed work\"", lines[2]
    assert_equal "      answer: bin/nabu yes #{asked.number} · bin/nabu no #{asked.number}", lines[3]
    assert_equal "in force: 1", lines[4]
    number = approvals.find(force).number
    assert_equal "  #{number}  crawl e-rara — up to 2h elapsed; used 0s elapsed, left 2h elapsed; standing", lines[5]
    assert_equal "      approved by the owner (at a terminal) 2026-12-23; words \"go ahead\"", lines[6]
    assert_equal "closed since the owner last looked (no marker yet — every closed one): 1", lines[7]
    assert_match(/\A  3  load beta — closed 2026-12-23: cancelled by the owner \(no 3\)\z/, lines[8])
    assert_match(/answered no by the owner \(at a terminal\) 2026-12-23/, lines[9])

    approvals.mark_read!
    @now += 60
    assert_equal "closed since the owner last looked (the marker of 2026-12-23): none",
                 R.new(approvals: approvals).lines.last, "closed before the marker is not listed again"
    compact = R.new(approvals: approvals).lines(compact: true)
    assert_match(/\A  1  load wellcome — asks up to 1h elapsed; price ~10m \(ledger: load\) · asked by the loop /,
                 compact[1])
  end

  # The carry-over report: the approvals in force the closing rule would
  # close now — spent, or their job finished per kind — and nothing else;
  # it writes nothing.
  def test_closable_names_what_the_rule_would_close_and_closes_nothing
    spent = approve("load", "spent", hours: 2)
    approvals.begin_run!(spent, run_id: "r0", pid: 1)
    approvals.progress!(spent, run_id: "r0", seconds: 7200, bytes: nil) # died: no end, so not closed yet
    loaded = approve("load", "done")
    ran(loaded, state: "finished", exit_status: 0)
    backlog = approve("load", "more")
    ran(backlog, state: "finished", exit_status: 0)
    failed = approve("embed", "corpus")
    ran(failed, state: "finished", exit_status: 1)
    embedded = approve("maintain", "corpus")
    ran(embedded, state: "finished", exit_status: 0)
    crawl = approve("crawl", "complete")
    standing = approve("crawl", "kept", standing: true)
    approve("crawl", "open")

    report = R.new(approvals: approvals, cards: cards, complete: ->(_k, scope) { %w[complete kept].include?(scope) },
                   backlog: ->(slug) { { "done" => 0, "more" => 12 }[slug] })
    before = Dir.glob(File.join(A.dir(@local), "*.yml")).to_h { |path| [path, File.read(path)] }
    closable = report.closable.to_h { |item| [item.record.id, item.reason] }

    assert_equal [spent, loaded, embedded, crawl].sort, closable.keys.sort
    assert_equal "its hours limit is spent", closable[spent]
    assert_match(/\Aits last load \(.+\) ended succeeded with no backlog left\z/, closable[loaded])
    assert_match(/\Aits last run \(.+\) ended succeeded\z/, closable[embedded])
    assert_equal "the crawl's cone is exhausted (the roster reads complete)", closable[crawl]
    refute closable.key?(standing), "a standing approval does not close on a finished job"
    refute closable.key?(backlog), "a load with a backlog left is not finished"
    refute closable.key?(failed), "a run that failed is not a finished job"
    after = Dir.glob(File.join(A.dir(@local), "*.yml")).to_h { |path| [path, File.read(path)] }
    assert_equal before, after, "the report writes nothing"
  end
end
