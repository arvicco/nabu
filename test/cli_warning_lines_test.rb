# frozen_string_literal: true

require "test_helper"

# The CLI text of the load-settlement warnings, pinned at the seam both
# print paths render through: [line, colour] pairs, so text AND colour are
# asserted without capturing a terminal. A tripped parse breaker is a
# refusal (rows KEPT pending the operator) — red on sync and rebuild alike;
# the advisory lines stay yellow.
class CLIWarningLinesTest < Minitest::Test
  def cli = Nabu::CLI.new

  def report(parse_withdrawn: 0, parse_held: 0, errored: 1)
    Nabu::Store::LoadReport.new(added: 0, updated: 0, skipped: 3, withdrawn: parse_withdrawn,
                                errored: errored, parse_withdrawn: parse_withdrawn, parse_held: parse_held)
  end

  def breaker_text(slug, count, noun: "document(s)")
    "PARSE BREAKER: #{count} held #{noun} now fail to parse — this looks like a parser regression; " \
      "their rows were KEPT (still served). If the change is intended, accept the withdrawals with: " \
      "bin/nabu sync #{slug} --parse-only --force"
  end

  def test_rebuild_warning_lines_are_pinned_with_their_colours
    quarantine = Nabu::Health::Finding.new(kind: :quarantine_delta, severity: :loud, message: "quarantine moved")
    outcomes = [
      Nabu::Rebuild::Outcome.new(slug: "beta", report: report(parse_held: 11, errored: 11), quarantine: quarantine),
      Nabu::Rebuild::Outcome.new(slug: "glossy", report: report(parse_withdrawn: 2),
                                 noun: Nabu::Store::LoadReport::ENTRY_NOUN)
    ]
    result = Struct.new(:warnings).new(outcomes)

    assert_equal [
      ["  WARNING: beta quarantine moved", :yellow],
      ["  WARNING: beta #{breaker_text('beta', 11)}", :red],
      ["  WARNING: glossy withdrew 2 held entr(ies) whose file no longer parses " \
       "(quarantined or skipped by rule; 1 file(s) errored this run)", :yellow]
    ], cli.send(:outcome_warning_lines, result)
  end

  def test_sync_parse_breaker_line_is_red_and_advisories_stay_yellow
    findings = [
      Nabu::Health::Finding.new(kind: :parse_withdrawal, severity: :loud, message: "withdrew 1 held document(s)"),
      Nabu::Health::Finding.new(kind: :parse_breaker, severity: :loud, message: breaker_text("failing", 13))
    ]
    outcome = Nabu::SyncRunner::Outcome.new(slug: "failing", fetch_report: nil, load_report: report, breaker: nil,
                                            indexed: nil, warnings: findings, discovery: nil)

    assert_equal [
      ["  ! withdrew 1 held document(s)", :yellow],
      ["  ! #{breaker_text('failing', 13)}", :red]
    ], cli.send(:sync_warning_lines, outcome)
  end

  # A held whole-index step: the stop line leads the warnings (yellow —
  # a status, not an error), and the counts line says HELD.
  def test_a_held_index_step_prints_its_stop_line_first
    price = Nabu::IndexPreflight::Stage.new(scope: "lsj", stage: "fts_shadow", seconds: 4_200.0, ledgered: true,
                                            basis: "ledger: last run 70m00s over 149,000,000 rows; scaled for " \
                                                   "149,000,000")
    held = Nabu::SyncRunner::IndexHeld.new(slug: "lsj", written: 1_200_000, deleted: 1_100_000,
                                           rows: 149_000_000, price: price)
    outcome = Nabu::SyncRunner::Outcome.new(slug: "lsj", fetch_report: nil, load_report: report, breaker: nil,
                                            indexed: held, warnings: [], discovery: nil)

    assert_equal [["  lsj: index step HELD — the write path is the whole-index passages_fts shadow: ~149,000,000 " \
                   "rows to re-derive (this slice: 1,200,000 written, 1,100,000 deleted), forecast ~70m00s (ledger: " \
                   "last run 70m00s over 149,000,000 rows; scaled for 149,000,000). Not started (no terminal " \
                   "attached, no --allow-whole-index): the load is in and the slice is left pending (index doctor " \
                   "lists it). Run the index step with: bin/nabu index refresh lsj", :yellow]],
                 cli.send(:sync_warning_lines, outcome)
    assert_includes cli.send(:format_sync_outcome, outcome), "  index HELD (whole-index shadow — see below)"
  end

  # The held cjk lane append (the shadow's hold rule over the lane's
  # arrival append): its own stop line and counts-line words.
  def test_a_held_cjk_append_prints_its_own_stop_line
    price = Nabu::IndexPreflight::Stage.new(scope: "kr", stage: "cjk_append", seconds: 1_800.0,
                                            basis: "ledger: last run 36m40s over 1,000,000 rows; scaled for 900,000")
    held = Nabu::SyncRunner::IndexHeld.new(slug: "kr", written: 900_000, deleted: 0, rows: 900_000, price: price,
                                           write_path: :cjk_append)
    outcome = Nabu::SyncRunner::Outcome.new(slug: "kr", fetch_report: nil, load_report: report, breaker: nil,
                                            indexed: held, warnings: [], discovery: nil)

    assert_equal [["  kr: index step HELD — the cjk bigram lane append is past the 15m00s inline budget: ~900,000 " \
                   "live passages to append to the cjk bigram lane (flagged, absent from its built scope), forecast " \
                   "~30m00s (ledger: last run 36m40s over 1,000,000 rows; scaled for 900,000). Not started (no " \
                   "terminal attached, no --allow-whole-index): the load is in and the slice is left pending (index " \
                   "doctor lists it). Run the index step with: bin/nabu index refresh kr", :yellow]],
                 cli.send(:sync_warning_lines, outcome)
    assert_includes cli.send(:format_sync_outcome, outcome), "  index HELD (cjk lane append — see below)"
  end

  def test_a_skipped_planner_stats_pass_is_stated_with_its_age
    skipped = Nabu::SyncRunner::AnalyzeSkipped.new(age: 754.0, scope: "catalog + index")
    out, = capture_io { cli.send(:print_analyzed, skipped) }

    assert_equal "  analyze skipped: the last catalog + index planner-stats pass finished 12m34s ago " \
                 "(under the 60m00s window; --reanalyze forces it)\n", out
  end
end
