# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/tooling_check"

# The tooling segment's half of the board check: a phase whose number
# divides by three must name a tooling packet or say in one line why it
# carries none, and the closed gate must have stamped its scenario tally
# on the tooling board.
class ToolingCheckTest < Minitest::Test
  REGISTER = <<~REG
    # Phase register

    ## P215 · Something
    **Time: 1h, PR #262 MERGED 2026-12-20.**

    ## P214 · Something else
    **Time: 2h; PR #261 MERGED 2026-12-13 (merge commit abc).**
  REG

  def board(rows)
    <<~BOARD
      # The tooling board

      ## 4 · Scenario tally (stamped at every gate)
      | Date | Gate | Pass | Wrong | Cannot be asked | Slow | Unverified | Named failures |
      |---|---|---|---|---|---|---|---|
      #{rows.join("\n")}

      ## 5 · The outside yardstick
      | 2027-01-01 | not a tally row |
    BOARD
  end

  def with_boards(plan_name: "p215-plan.md", plan_text: "# P215\n", register: REGISTER, tooling: board([]))
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, plan_name), plan_text)
      File.write(File.join(dir, "phase-register.md"), register) if register
      if tooling
        FileUtils.mkdir_p(File.join(dir, "tooling"))
        File.write(File.join(dir, "tooling", "plan.md"), tooling) unless tooling == :dir_only
      end
      yield dir
    end
  end

  def check(dir) = Nabu::Ops::ToolingCheck.new(boards_dir: dir).run

  STAMPED = "| 2026-12-19 | the gate | 20 | 12 | 11 | 5 | 2 | wrong: 1 |"

  def test_no_tooling_board_skips
    with_boards(tooling: nil) do |dir|
      report = check(dir)
      assert report.skipped
      assert_predicate report, :clean?
    end
  end

  def test_a_phase_divisible_by_three_without_a_tooling_packet_flags
    with_boards(plan_name: "p216-plan.md", plan_text: "# P216\nPackets only.\n", tooling: board([STAMPED])) do |dir|
      report = check(dir)
      refute_predicate report, :clean?
      assert_match(/p216-plan\.md: P216 divides by three .*tooling/, report.findings.join("\n"))
    end
  end

  def test_a_tooling_packet_or_a_stated_reason_passes
    ["# P216\nThe tooling segment: the scenario runner's first rung.\n",
     "# P216\n- Tooling: concordance sort\n",
     "# P216\nThis phase carries no tooling packet: the rung-1 rows wait on the work registry.\n"].each do |text|
      with_boards(plan_name: "p216-plan.md", plan_text: text, tooling: board([STAMPED])) do |dir|
        assert_predicate check(dir), :clean?, text
      end
    end
  end

  def test_a_phase_not_divisible_by_three_owes_no_tooling_packet
    with_boards(plan_name: "p217-plan.md", plan_text: "# P217\n", tooling: board([STAMPED])) do |dir|
      assert_predicate check(dir), :clean?
    end
  end

  def test_a_closed_gate_without_a_tally_stamp_flags
    old = "| 2026-12-12 | an older gate | 19 | 13 | 11 | 5 | 2 | wrong: 1 |"
    with_boards(tooling: board([old])) do |dir|
      report = check(dir)
      refute_predicate report, :clean?
      assert_match(%r{tooling/plan\.md: no scenario tally for the closed gate of P215 .*2026-12-13},
                   report.findings.join("\n"))
    end
  end

  def test_a_stamp_in_the_closed_phase_or_naming_it_passes
    with_boards(tooling: board([STAMPED])) { |dir| assert_predicate check(dir), :clean? }
    with_boards(tooling: board(["| 2026-12-12 | P215 gate | 20 | 12 | 11 | 5 | 2 | - |"])) do |dir|
      assert_predicate check(dir), :clean?
    end
  end

  def test_a_board_without_its_tally_section_flags
    with_boards(tooling: "# The tooling board\n") do |dir|
      assert_match(/no scenario tally section/, check(dir).findings.join("\n"))
    end
    with_boards(tooling: :dir_only) do |dir|
      assert_match(%r{tooling/plan\.md is absent}, check(dir).findings.join("\n"))
    end
  end

  def test_a_register_too_young_to_name_a_closed_gate_skips_the_stamp_probe
    young = "# Phase register\n\n## P215 · Something\n**Time: 1h, PR #262 open.**\n"
    with_boards(register: young) { |dir| assert_predicate check(dir), :clean? }
    with_boards(register: nil) { |dir| assert_predicate check(dir), :clean? }
  end
end
