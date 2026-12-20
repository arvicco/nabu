# frozen_string_literal: true

require "test_helper"
require "nabu/ops/run_roster"

# The roster at a glance (Nabu::Ops::RunRoster::Table): the summary line,
# a header and one fixed-column row per declared crawl, cut to the
# terminal width — built from the roster's Row values alone.
class RunRosterTableTest < Minitest::Test
  R = Nabu::Ops::RunRoster
  T = R::Table
  AT = Time.utc(2026, 12, 10, 14, 30)

  def measure(unloaded, exact: true)
    Nabu::Ops::LoadBacklog::Measure.new(held: 100, baseline: 100 - unloaded, unloaded: unloaded, exact: exact,
                                        last_load_at: nil)
  end

  def row(slug, state, held: nil, remaining: nil, event: nil, at: AT, approval: nil, unloaded: nil, index: nil,
          reason: nil)
    R::Row.new(slug: slug, state: state, pid: (4242 if %w[running died].include?(state)), reason: reason,
               held: held, remaining: remaining, counts_from: held && "ledger", lanes: [], last_event: event,
               last_event_at: (at if event), approval: approval, run_card: nil, log: nil,
               start_command: (unless %w[running complete suspended].include?(state)
                                 "bin/nabu runs start crawl #{slug}"
                               end),
               stop_command: ("bin/nabu runs stop 20261210-crawl-#{slug}" if state == "running"),
               no_start: ("suspended by declaration: upstream asks for a pause" if state == "suspended"),
               unloaded: unloaded, load_command: nil, index_state: index,
               heal_command: index && "bin/nabu index refresh #{slug}")
  end

  # Twelve crawls: all four main states, one failed load, one approval in
  # force (and one spent), counts from one digit to millions.
  def rows
    [
      row("wellcome", "running", held: 1_204_331, remaining: 88_120, event: "SLICE wellcome/works #3 [yield]: +40 held",
                                 approval: R::Approval.new(id: "a1", in_force: true, note: "5h20m left"),
                                 unloaded: measure(40)),
      row("e-rara", "stopped", held: 51_877, remaining: 0,
                               event: "LOAD e-rara (run card c9) — the finished crawl loads what it fetched; " \
                                      "load finished, exit 1 (sync --parse-only; slice left pending)",
                               unloaded: measure(1_877, exact: false), reason: "cone end — every lane exhausted"),
      row("zenon", "stopped", held: 9, remaining: 3, event: "SUMMARY zenon: 1 slice(s), +0 held, held 9, " \
                                                            "remaining 3, 1s — stop requested",
                              approval: R::Approval.new(id: "a2", in_force: false, note: "hours spent"),
                              unloaded: measure(0), reason: "stop requested"),
      row("bnf-gallica", "stopped", held: 300, remaining: 12,
                                    event: "SUMMARY bnf-gallica: 3 slice(s), +0 held, held 300, remaining 12, 9m — " \
                                           "3 consecutive zero-yield slice(s) — the declared budget",
                                    reason: "3 consecutive zero-yield slice(s)"),
      row("ndl-kotenseki", "suspended", held: 77, remaining: 1_000, event: "slice main: all_refused, +0 held, held 77"),
      row("archive-org", "suspended", held: nil, remaining: nil),
      row("hathi", "complete", held: 4_500, remaining: 0, event: "slice volumes: cone_exhausted, +0 held, held 4500",
                               unloaded: measure(0)),
      row("biodiv", "complete", held: 12, remaining: 0, event: "slice pages: cone_exhausted, +0 held, held 12"),
      row("mdz", "running", held: 20, remaining: 5, event: "START mdz/pages (pid 4242): held 20, remaining 5"),
      row("ecodices", "stopped", held: 8_000, remaining: 220,
                                 event: "RESUME ecodices: the load returned finished — fetching continues"),
      row("tlg-lexica", "complete", held: 31, remaining: 0, event: "slice entries: yield, +1 held, held 31"),
      row("polona", "suspended", held: 5, remaining: 6, event: "SLICE polona/scans #2 [all-refused]: +0 held")
    ]
  end

  def lines(width) = T.render(rows, width: width).lines(chomp: true)

  # The header and the twelve rows.
  def table(width) = lines(width)[1..13]

  def test_the_summary_line_stays_on_top
    assert_equal "paced crawls: 12 declared — 2 running, 4 stopped, 3 complete, 3 suspended", lines(120).first
  end

  def test_rows_sort_running_stopped_suspended_complete_then_by_name
    slugs = table(120).drop(1).map { |text| text.split.first }
    assert_equal %w[mdz wellcome bnf-gallica e-rara ecodices zenon archive-org ndl-kotenseki polona biodiv hathi
                    tlg-lexica], slugs
  end

  def test_columns_align_and_numbers_right_align_when_wide
    header, *body = table(120)
    assert_match(/\A  source +state +held +remaining +unloaded +approval +last event\z/, header)
    # every column starts where its header starts (left) or ends where it ends (right)
    left = %w[source state approval].map { |word| header.index(word) } << header.index("last event")
    right = %w[held remaining unloaded].map { |word| header.index(word) + word.length }
    body.each do |text|
      left.each do |col|
        refute_equal " ", text[col], "left column at #{col} in #{text.inspect}"
        assert_equal " ", text[col - 1], "gap before column #{col} in #{text.inspect}"
      end
      right.each do |col|
        assert_equal " ", text[col], "gap after column end #{col} in #{text.inspect}"
        refute_equal " ", text[col - 1], "right-aligned digit at #{col - 1} in #{text.inspect}"
      end
    end
    wellcome = body.find { |text| text.include?("wellcome") }
    assert_match(/\A  wellcome +running +1,204,331 +88,120 +40 +5h20m left +2026-12-10 yield\z/, wellcome)
    assert(lines(120).all? { |text| text.length <= 120 })
  end

  def test_cells_read_the_row
    body = table(120).drop(1)
    cell = ->(slug) { body.find { |text| text.split.first == slug } }
    assert_match(/  e-rara +stopped ! +51,877 +0 +≤1,877 +none +2026-12-10 failed\z/, cell.call("e-rara"))
    assert_match(/  zenon +stopped +9 +3 +0 +spent +2026-12-10 stopped\z/, cell.call("zenon"))
    assert_match(/  bnf-gallica +stopped +300 +12 +— +none +2026-12-10 zero-yield\z/, cell.call("bnf-gallica"))
    assert_match(/  archive-org +suspended +\? +\? +— +none +—\z/, cell.call("archive-org"))
    assert_match(/  hathi +complete +4,500 +0 +0 +— +2026-12-10 exhausted\z/, cell.call("hathi"))
    assert_match(/ 2026-12-10 loaded\z/, cell.call("ecodices"))
    assert_match(/ 2026-12-10 zero-yield\z/, cell.call("polona"))
    assert_match(/ 2026-12-10 zero-yield\z/, cell.call("ndl-kotenseki"))
    assert_match(/ 2026-12-10 start\z/, cell.call("mdz"))
  end

  def test_the_failed_mark_stands_only_on_the_failed_load_and_is_explained
    marked = table(120).drop(1).select { |text| text.include?(" ! ") }
    assert_equal(["e-rara"], marked.map { |text| text.split.first })
    assert_includes lines(120), "! the last load or slice failed"
    assert_match(%r{\Adetail: bin/nabu runs roster --detail .*bin/nabu runs roster SLUG\z}, lines(120).last)

    pending = row("x", "stopped", held: 1, remaining: 1, index: "pending")
    assert_match(/  x +stopped ! /, T.render([pending]).lines[2])
    refute_match(/!/, T.render([row("y", "stopped", held: 1, remaining: 1)]))
  end

  def test_rows_are_cut_to_80_columns_with_an_ellipsis
    text = lines(80)
    assert(text.all? { |each| each.length <= 80 }, text.find { |each| each.length > 80 })
    cut = text.select { |each| each.end_with?("…") }
    refute_empty cut, "the twelve rows do not fit 80 columns"
    wide = lines(120)
    text.zip(wide).each do |narrow, full|
      if narrow.end_with?("…") then assert full.start_with?(narrow.delete_suffix("…"))
      else assert_equal full, narrow
      end
    end
  end

  def test_the_width_off_a_terminal_is_a_hundred
    assert_equal 100, T.width(io: StringIO.new)
    tty = Object.new
    def tty.tty? = true
    def tty.winsize = [50, 132]
    assert_equal 132, T.width(io: tty)
    assert_equal T.render(rows, width: 100), R.table(rows)
  end

  # A slice that met a whole-site block reads "blocked", whatever it
  # yielded before the block began.
  def test_an_upstream_refusing_slice_reads_blocked
    blocked = row("hawr", "stopped", held: 7, remaining: 3,
                                     event: "slice entries: upstream_refusing, +5 held, held 7")
    assert_match(/ 2026-12-10 blocked\z/, T.render([blocked]).lines(chomp: true)[2])
  end

  # A complete crawl has nothing pending: its approval's unused budget is
  # not a clock, so the table shows a dash, and the detail forms name the
  # budget as unused.
  def test_a_complete_row_shows_no_approval_time_and_the_detail_says_unused
    approval = R::Approval.new(id: "a9", in_force: true, note: "1h28m left")
    done = row("arak", "complete", held: 7, remaining: 0, event: "slice books: cone_exhausted, +0 held, held 7",
                                   approval: approval)
    cells = T.render([done]).lines(chomp: true)[2]
    assert_match(/\A  arak +complete +7 +0 +— +— +2026-12-10 exhausted\z/, cells)
    refute_match(/left/, cells)

    assert_match(/^approval: +a9: 1h28m unused \(the crawl is complete\)$/, R.detail(done))
    assert_match(/approval: a9: 1h28m unused \(the crawl is complete\)/, R.render([done]))

    open = row("open", "stopped", held: 7, remaining: 3, approval: approval)
    assert_match(/ 1h28m left/, T.render([open]).lines(chomp: true)[2], "an unfinished crawl keeps its clock")
    assert_match(/approval: +a9 in force \(1h28m left\)/, R.detail(open))
  end

  # A crawl's own load that held its whole-index pass: the load is in
  # (exit 0), so the row reads "held", marked, and the note names the
  # command that runs the step.
  def test_a_load_that_held_its_index_step_reads_held_with_the_mark
    loaded = "LOADED arak (run card c4): exit 0 — load arak done: sync --parse-only — last: alpha: index step " \
             "HELD — … the slice is left pending (index doctor lists it). Run the index step with: bin/nabu index " \
             "refresh arak; index step HELD: the whole-index pass was not started, the slice waits for it — run " \
             "it with: bin/nabu index refresh arak (2m)"
    held = row("arak", "complete", held: 7, remaining: 0, event: loaded, index: "pending")
    text = T.render([held]).lines(chomp: true)
    assert_match(/\A  arak +complete ! +7 +0 +— +— +2026-12-10 held\z/, text[2])
    assert_includes text, "! held: the load is in, its whole-index pass was not started — " \
                          "bin/nabu index refresh SLUG runs it"
    refute_includes text, "! the last load or slice failed", "a held load did not fail"
  end

  # --detail keeps the two-line form: the same summary, two lines per crawl
  # with the commands and reasons.
  def test_detail_reproduces_the_two_line_form
    text = R.render(rows).lines(chomp: true)
    assert_equal lines(120).first, text.first
    assert_equal 1 + (12 * 2), text.size
    assert_match(/\A  wellcome +running \(pid 4242\) +held 1,204,331, remaining 88,120 · unloaded 40 +approval: a1 /,
                 text.find { |each| each.start_with?("  wellcome ") })
    assert_includes text, "      stop: bin/nabu runs stop 20261210-crawl-wellcome · last 2026-12-10 14:30 UTC: " \
                          "SLICE wellcome/works #3 [yield]: +40 held"
    assert(text.any? { |each| each.include?("no start: suspended by declaration: upstream asks for a pause") })
  end
end
