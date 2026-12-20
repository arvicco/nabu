# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/acquisition_shape_check"

# The shape of the acquisition board after the rulings of 2026-12-20: a
# segment section opens with its tables and closes with the next basket,
# and every candidate on the ladder carries its share before 1500 and its
# text quality. Sections and ladders written before the ruling are read
# as history, never flagged.
class AcquisitionShapeCheckTest < Minitest::Test
  LADDER_HEAD = "## 1 · The coverage-goals ladder  [re-ranked 2026-12-21 from the coverage table]"

  def with_plan(text)
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "acquisition"))
      File.write(File.join(dir, "acquisition", "plan.md"), text)
      yield Nabu::Ops::AcquisitionShapeCheck.new(boards_dir: dir).run
    end
  end

  def test_a_segment_section_with_opening_tables_and_closing_basket_passes
    plan = <<~MD
      # Plan

      ## P901 segment (2026-12-20) — the first segment in the ruled shape
      **Opening tables.** The coverage table of 2026-12-20; the catalogue read by language.
      **Scouting.** Three desks.
      **Closing basket.** the Old Irish glosses (40,000 passages), three dictionaries.
    MD
    with_plan(plan) { |report| assert_predicate report, :clean? }
  end

  def test_a_segment_section_missing_either_part_flags_by_name
    plan = <<~MD
      ## P901 segment (2026-12-20) — opened, never closed
      **Opening tables.** The coverage table.

      ## P903 segment (2026-12-24) — closed without its tables
      Closing basket: the Halle prints.
    MD
    with_plan(plan) do |report|
      refute_predicate report, :clean?
      text = report.findings.join("\n")
      assert_match(/P901 segment.*closing basket/i, text)
      assert_match(/P903 segment.*opening tables/i, text)
      assert_equal 2, report.findings.size
    end
  end

  def test_segment_sections_before_the_ruling_are_history
    plan = <<~MD
      ## P899 segment (2026-12-13) — the walled sources
      Nine hosts refuse programs.
    MD
    with_plan(plan) { |report| assert_predicate report, :clean? }
  end

  def test_a_ladder_table_needs_both_columns_filled_on_every_row
    plan = <<~MD
      #{LADDER_HEAD}

      | Rung | Gap | Readiness | Share before 1500 | Text quality |
      |---|---|---|---|---|
      | Old Irish | large | ready | 100% | edited |
      | Gallica | large | wave | not known |  |

      ## 2 · Calendar probes
    MD
    with_plan(plan) do |report|
      refute_predicate report, :clean?
      assert_equal 1, report.findings.size
      assert_match(/Gallica.*text quality/i, report.findings.first)
    end
  end

  def test_a_ladder_table_without_the_columns_flags_once
    plan = <<~MD
      #{LADDER_HEAD}

      | Rung | Gap | Readiness |
      |---|---|---|
      | Old Irish | large | ready |
    MD
    with_plan(plan) do |report|
      assert_equal 1, report.findings.size
      assert_match(/share before 1500.*text quality/i, report.findings.first)
    end
  end

  def test_numbered_ladder_rungs_must_name_both
    plan = <<~MD
      #{LADDER_HEAD}

      1. **Old Irish glosses**. Share before 1500: 100%. Text quality: edited. READY.
      2. **The Halle prints**. Text quality: uncorrected machine reading. A wave the owner names.
    MD
    with_plan(plan) do |report|
      assert_equal 1, report.findings.size
      assert_match(/rung 2.*Halle.*share before 1500/i, report.findings.first)
    end
  end

  def test_a_ladder_from_before_the_ruling_is_noted_not_flagged
    plan = <<~MD
      ## 1 · The coverage-goals ladder  [re-ranked 2026-12-10 from the full desk re-census]

      1. **Freshness of what is held** — READY.

      ## 1-prev · The ladder of 2026-11-13 (kept for its records)  [re-ranked 2026-11-13]
    MD
    with_plan(plan) do |report|
      assert_predicate report, :clean?
      assert_match(/2026-12-10.*before the ruling/i, report.notes.join("\n"))
    end
  end

  def test_missing_boards_skip_cleanly
    Dir.mktmpdir do |dir|
      report = Nabu::Ops::AcquisitionShapeCheck.new(boards_dir: File.join(dir, "absent")).run
      assert report.skipped
      assert_predicate report, :clean?

      report = Nabu::Ops::AcquisitionShapeCheck.new(boards_dir: dir).run
      assert report.skipped
    end
  end
end
