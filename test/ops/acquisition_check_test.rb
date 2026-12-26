# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/acquisition_check"

# The acquisition segment's machine check (the P169–P171 rail-slice
# omission class): the CURRENT phase plan doc must carry its alternating
# segment (odd = acquisition, even = outreach) or an explicit
# carries-none justification, and no rail source may sit untouched since
# before the previous phase's merge.
class AcquisitionCheckTest < Minitest::Test
  MERGED_ROWS = <<~REG
    # Phase register

    ## P172 · Something
    **Time: 1h, PR #218 merged 2026-11-20.**

    ## P171 · Something else
    **Time: 4h, PR #217 merged 2026-11-12.**
  REG

  def with_board(plan_name:, plan_text:, register: MERGED_ROWS)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, plan_name), plan_text)
      File.write(File.join(dir, "phase-register.md"), register)
      adapters = File.join(dir, "adapters")
      FileUtils.mkdir_p(adapters)
      File.write(File.join(adapters, "wellcome.rb"),
                 "ZIP = Spec.new(schedule: Nabu::PacedCrawl::Schedule.new(cadence: :per_phase))\n")
      ledger = File.join(dir, "history.sqlite3")
      db = Sequel.sqlite(ledger)
      db.create_table(:runs) do
        primary_key :id
        String :source_slug
        Time :started_at
        String :status
      end
      yield dir, adapters, ledger, db
    end
  end

  def check(dir, adapters, ledger)
    Nabu::Ops::AcquisitionCheck.new(boards_dir: dir, adapters_dir: adapters, ledger_path: ledger).run
  end

  def test_an_odd_phase_plan_without_an_acquisition_segment_flags
    with_board(plan_name: "p173-plan.md", plan_text: "# P173\nPackets only.\n") do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.now, status: "succeeded")
      report = check(dir, adapters, ledger)

      refute_predicate report, :clean?
      assert_match(/p173-plan\.md.*acquisition segment/i, report.findings.join("\n"))
    end
  end

  def test_a_justified_empty_passes_and_an_even_phase_wants_outreach
    odd = "# P173\nThis phase carries no acquisition segment: the rail is cone-complete and no scout fits.\n"
    with_board(plan_name: "p173-plan.md", plan_text: odd) do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.now, status: "succeeded")
      assert_predicate check(dir, adapters, ledger), :clean?
    end

    with_board(plan_name: "p174-plan.md", plan_text: "# P174\nNo segments here.\n") do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.now, status: "succeeded")
      report = check(dir, adapters, ledger)

      refute_predicate report, :clean?
      assert_match(/outreach segment/i, report.findings.join("\n"))
    end
  end

  def test_a_rail_source_untouched_since_before_the_previous_merge_flags
    plan = "# P173\nAcquisition segment: slices below.\n"
    with_board(plan_name: "p173-plan.md", plan_text: plan) do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.utc(2026, 11, 1), status: "succeeded")
      report = check(dir, adapters, ledger)

      refute_predicate report, :clean?
      assert_match(/wellcome.*2026-11-01.*owes/i, report.findings.join("\n"))
    end
  end

  # A crawl parked on the operator's word (its Schedule's `parked:`
  # declaration) owes no slice, however long it has been quiet.
  def test_a_parked_rail_source_owes_no_slices
    plan = "# P173\nAcquisition segment: slices below.\n"
    with_board(plan_name: "p173-plan.md", plan_text: plan) do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.utc(2026, 11, 1), status: "succeeded")
      report = Nabu::Ops::AcquisitionCheck.new(boards_dir: dir, adapters_dir: adapters, ledger_path: ledger,
                                               parkings: { "wellcome" => "the operator's word" }).run
      assert_predicate report, :clean?, report.findings.join("\n")
    end
  end

  # A crawl writes the run ledger only when it LOADS: a crawl running for
  # days, fetching all along, has no ledger row until its first load. Its
  # own activity (live, a run card, a slice) counts as the source running.
  def test_a_crawl_running_or_crawled_since_the_merge_counts_though_it_never_loaded
    plan = "# P173\nAcquisition segment: slices below.\n"
    with_board(plan_name: "p173-plan.md", plan_text: plan) do |dir, adapters, ledger, _db|
      quiet = check(dir, adapters, ledger)
      assert_match(/rail source wellcome has never run/, quiet.findings.join("\n"))

      fetched = ->(slug) { Date.new(2026, 11, 21) if slug == "wellcome" }
      active = Nabu::Ops::AcquisitionCheck.new(boards_dir: dir, adapters_dir: adapters, ledger_path: ledger,
                                               crawl_activity: fetched)
      assert_predicate active.run, :clean?, active.run.findings.join("\n")

      stale = Nabu::Ops::AcquisitionCheck.new(boards_dir: dir, adapters_dir: adapters, ledger_path: ledger,
                                              crawl_activity: ->(_slug) { Date.new(2026, 11, 2) })
      assert_match(/rail source wellcome last ran 2026-11-02 — before/, stale.run.findings.join("\n"))
    end
  end

  # A crawl whose read waits on a run request nobody has answered yet
  # owes nothing the loop can give: the check names the request in a
  # note instead of a finding.
  def test_a_rail_source_waiting_on_an_open_run_request_is_a_note_not_a_finding
    plan = "# P173\nAcquisition segment: slices below.\n"
    with_board(plan_name: "p173-plan.md", plan_text: plan) do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.utc(2026, 11, 1), status: "succeeded")
      report = Nabu::Ops::AcquisitionCheck.new(boards_dir: dir, adapters_dir: adapters, ledger_path: ledger,
                                               open_requests: { "wellcome" => "crawl-wellcome (asked 2026-11-25)" })
                                          .run
      assert_predicate report, :clean?, report.findings.join("\n")
      assert_equal ["rail source wellcome waits on run request crawl-wellcome (asked 2026-11-25), " \
                    "not on a slice"], report.notes
    end
  end

  RequestCard = Struct.new(:name, :kind, :scope, :state, :day, keyword_init: true) do
    def asked = Struct.new(:day).new(day)
  end

  def test_open_requests_reads_asked_and_answered_crawl_or_load_requests_by_slug
    cards = [RequestCard.new(name: "crawl-ebl", kind: "crawl", scope: "ebl", state: "asked", day: "2026-12-20"),
             RequestCard.new(name: "crawl-bardic", kind: "crawl", scope: "bardic", state: "answered",
                             day: "2026-12-21"),
             RequestCard.new(name: "crawl-old", kind: "crawl", scope: "old", state: "ended", day: "2026-11-01"),
             RequestCard.new(name: "crawl-live", kind: "crawl", scope: "live", state: "running", day: "2026-12-01"),
             RequestCard.new(name: "embed-x", kind: "embed", scope: "x", state: "asked", day: "2026-12-01")]
    open = Nabu::Ops::AcquisitionCheck.open_requests(cards)

    assert_equal({ "ebl" => "crawl-ebl (asked 2026-12-20)", "bardic" => "crawl-bardic (answered, not started)" },
                 open)
  end

  RosterRow = Struct.new(:slug, :state, :last_event_at, keyword_init: true)
  CrawlCard = Struct.new(:kind, :scope, :live, :started_at, :heartbeat_at, :finished_at, keyword_init: true) do
    def live? = live
  end

  def test_a_complete_crawl_owes_no_slice
    today = Date.new(2026, 12, 13)
    rows = [RosterRow.new(slug: "done", state: "complete", last_event_at: Time.utc(2026, 11, 24)),
            RosterRow.new(slug: "parked", state: "stopped", last_event_at: Time.utc(2026, 11, 24))]
    activity = Nabu::Ops::AcquisitionCheck.crawl_activity(rows: rows, cards: [], today: today)

    assert_equal today, activity.call("done"), "nothing is left to fetch, so no slice can be owed"
    assert_equal Date.new(2026, 11, 24), activity.call("parked")
  end

  def test_crawl_activity_reads_live_crawls_as_today_and_otherwise_the_newest_crawl_event
    today = Date.new(2026, 12, 13)
    rows = [RosterRow.new(slug: "running", state: "running", last_event_at: Time.utc(2026, 12, 1)),
            RosterRow.new(slug: "sliced", state: "stopped", last_event_at: Time.utc(2026, 12, 5, 10)),
            RosterRow.new(slug: "carded", state: "stopped", last_event_at: Time.utc(2026, 11, 1)),
            RosterRow.new(slug: "live-card", state: "stopped", last_event_at: nil),
            RosterRow.new(slug: "quiet", state: "never-run", last_event_at: nil)]
    cards = [CrawlCard.new(kind: "crawl", scope: "carded", live: false, started_at: Time.utc(2026, 12, 2),
                           heartbeat_at: Time.utc(2026, 12, 3), finished_at: nil),
             CrawlCard.new(kind: "load", scope: "quiet", live: true, started_at: Time.utc(2026, 12, 12)),
             CrawlCard.new(kind: "crawl", scope: "live-card", live: true, started_at: Time.utc(2026, 11, 2))]
    activity = Nabu::Ops::AcquisitionCheck.crawl_activity(rows: rows, cards: cards, today: today)

    assert_equal today, activity.call("running")
    assert_equal Date.new(2026, 12, 5), activity.call("sliced")
    assert_equal Date.new(2026, 12, 3), activity.call("carded")
    assert_equal today, activity.call("live-card")
    assert_nil activity.call("quiet"), "a load card is no crawl"
    assert_nil activity.call("unknown")
  end

  # The register's recent row shapes, copied with the identifiers
  # neutralized (phase numbers, pull-request numbers, commit ids and
  # titles): an upper-case MERGED, a timestamp after the date, "by the
  # owner" between the word and the date, a second (sister) merge on the
  # newest row's own Time line, a later "merged" in a row's body, and an
  # open pull request. Newest first, as the register is kept.
  RECENT_ROWS = <<~REG
    # Phase register — the cost-and-yield ledger

    ---

    ## P905 · A phase
    **Time: 2h23m adoption→handover** ; PR #85 MERGED 2026-12-13 (https://github.com/example/repo/pull/85, merge commit 0000001) and sister PR #11 MERGED 2026-12-13 (merge commit 0000002); both branches deleted.. **Summary:** text.

    ## P904 · A phase
    **Time: 2h30m (adoption 2026-12-12T23:22:36Z → gate handover; lanes; suite runs); PR #84 MERGED 2026-12-12 (https://github.com/example/repo/pull/84, merge commit 0000003; branch deleted).**
    - **Shipped:**
      - a sister mint merged 2026-12-14 and synced

    ## P903 · A phase
    **Time: 3h50m (adoption → gate handover); PR #83 MERGED 2026-12-11T13:59:30Z (merge commit 0000004; sister #59 merged 13:59:18Z); branch deleted 2026-12-12.**

    ## P902 · A phase
    **Time: 1h46m (adoption → gate handover); PR #82 MERGED by the owner 2026-12-10 (merge 0000005); sister PR #58 merged the same day.**

    ## P901 · A phase
    **Time: 3h46m adoption→gate handover (wall time dominated by the first syncs + index); PR #81 open.** The even phase.

    ## P900 · A phase
    **Time: 4h41m adoption→gate handover; PR #80 merged 2026-11-13; the owner's full rebuild ran on the merged head (10h29m, clean).**
  REG

  def test_the_previous_merge_is_read_from_the_registers_recent_row_shapes
    plan = "# P907\nAcquisition segment: slices below.\n"
    with_board(plan_name: "p907-plan.md", plan_text: plan, register: RECENT_ROWS) do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.utc(2026, 12, 11), status: "succeeded")
      report = check(dir, adapters, ledger)

      assert_equal ["rail source wellcome last ran 2026-12-11 — before the previous phase's merge (2026-12-12); " \
                    "it owes slices (the per-phase schedule it declares in code)"], report.findings
    end
  end

  def test_one_merge_date_per_phase_row_so_two_merges_on_the_newest_row_never_shadow_the_previous_phase
    register = RECENT_ROWS.sub("PR #84 MERGED 2026-12-12", "PR #84 MERGED 2026-12-13")
    with_board(plan_name: "p907-plan.md", plan_text: "Acquisition segment.\n", register: register) do |dir, adapters,
                                                                                                         ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.utc(2026, 12, 12), status: "succeeded")
      assert_match(/previous phase's merge \(2026-12-13\)/, check(dir, adapters, ledger).findings.join("\n"))
    end
  end

  ROSTER = <<~MD
    # Source Acquisition Plan

    ## Appendix · The rail roster (mechanics, not the segment)

    | Source | Schedule | Position | Next |
    |---|---|---|---|
    | ndl-kotenseki | SUSPENDED (terminal desert) | zero yield | re-probe |
    | **wellcome** | per_phase ×3 | 3 clean slices | next odd phase |

    ## Later section
    | other | SUSPENDED | table |
  MD

  def roster_check(dir, adapters, ledger, suspensions, roster: ROSTER)
    FileUtils.mkdir_p(File.join(dir, "acquisition"))
    File.write(File.join(dir, "acquisition", "plan.md"), roster) if roster
    Nabu::Ops::AcquisitionCheck.new(boards_dir: dir, adapters_dir: adapters, ledger_path: ledger,
                                    suspensions: suspensions).run
  end

  def test_roster_suspensions_matching_the_declarations_pass
    with_board(plan_name: "p173-plan.md", plan_text: "Acquisition segment.\n") do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.now, status: "succeeded")
      report = roster_check(dir, adapters, ledger, { "ndl-kotenseki" => "await upstream OCR serving",
                                                     "wellcome" => nil })
      assert_predicate report, :clean?, report.findings.join("\n")
    end
  end

  def test_a_roster_suspension_mismatch_is_a_finding_both_ways
    with_board(plan_name: "p173-plan.md", plan_text: "Acquisition segment.\n") do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.now, status: "succeeded")
      report = roster_check(dir, adapters, ledger, { "ndl-kotenseki" => nil, "wellcome" => "upstream down",
                                                     "damos" => "gone quiet" })
      findings = report.findings.join("\n")
      assert_equal 3, report.findings.size, findings
      assert_match(/roster row ndl-kotenseki is marked SUSPENDED but its Schedule declaration is not suspended/,
                   findings)
      assert_match(/wellcome declares suspended: "upstream down" in code but its rail roster row is not marked/,
                   findings)
      assert_match(/damos declares suspended: "gone quiet" in code but it has no rail roster row/, findings)
    end
  end

  def test_a_suspended_rail_source_owes_no_slices
    plan = "# P173\nAcquisition segment: slices below.\n"
    with_board(plan_name: "p173-plan.md", plan_text: plan) do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.utc(2026, 11, 1), status: "succeeded")
      roster = ROSTER.sub("| **wellcome** | per_phase ×3", "| **wellcome** | SUSPENDED")
      report = roster_check(dir, adapters, ledger, { "ndl-kotenseki" => "await upstream OCR serving",
                                                     "wellcome" => "parked" }, roster: roster)
      assert_predicate report, :clean?, report.findings.join("\n")
    end
  end

  def test_the_roster_probe_skips_without_the_board_or_the_declarations
    with_board(plan_name: "p173-plan.md", plan_text: "Acquisition segment.\n") do |dir, adapters, ledger, db|
      db[:runs].insert(source_slug: "wellcome", started_at: Time.now, status: "succeeded")
      assert_predicate roster_check(dir, adapters, ledger, { "wellcome" => "x" }, roster: nil), :clean?
      assert_predicate roster_check(dir, adapters, ledger, nil), :clean?
    end
  end

  def test_missing_boards_or_ledger_skip_cleanly
    Dir.mktmpdir do |dir|
      report = Nabu::Ops::AcquisitionCheck.new(boards_dir: File.join(dir, "none"),
                                               adapters_dir: dir, ledger_path: File.join(dir, "no.sqlite3")).run

      assert_predicate report, :skipped
      assert_predicate report, :clean?
    end
  end
end
