# frozen_string_literal: true

require "test_helper"
require "date"
require "tmpdir"
require "fileutils"

module Ops
  # Nabu::Ops::WatchSweepCheck (`rake boards:check`): the GitHub watch list
  # is swept at every phase opening, so its newest "checked" date can be no
  # older than the open phase's adoption date. The boards below are
  # synthetic fixtures in a temp dir (the real boards are gitignored).
  class WatchSweepCheckTest < Minitest::Test
    def check(files)
      Dir.mktmpdir do |dir|
        files.each do |rel, body|
          path = File.join(dir, rel)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, body)
        end
        return Nabu::Ops::WatchSweepCheck.new(boards_dir: dir).run
      end
    end

    def register(*rows)
      "# Register\n\n## GH watch list (poll at every gate)\n\n" \
        "Format: `- <id> · <owner/repo>#<num> · checked <date> · <state>`\n\n" \
        "#{rows.map { |row| "#{row}\n" }.join}\n## Threads\n\n- not a watch row\n"
    end

    def row(id, checked, state = "OPEN", repo: "example/repo#7")
      "- #{id} · #{repo} · checked #{checked} · #{state}"
    end

    def adopted(number, stamp = "2026-12-30T06:29:28Z")
      "# P#{number} \"A phase\" — ADOPTED #{stamp}, running.\n\nBody.\n"
    end

    def closed(number)
      "# P#{number} \"A phase\" — CLOSED 2026-12-29: pull request 9 merged by the owner.\n"
    end

    def test_a_sweep_on_the_adoption_day_passes
      report = check("loop-state" => "phase=12\nstate=running\n", "p12-plan.md" => adopted(12),
                     "p11-plan.md" => closed(11),
                     "register.md" => register(row("w-1", "2026-12-30"), row("w-2", "2026-12-29")))

      refute_predicate report, :skipped
      assert_predicate report, :clean?
      assert_equal 12, report.phase
      assert_equal Date.new(2026, 12, 30), report.adopted
      assert_equal Date.new(2026, 12, 30), report.newest
    end

    def test_no_sweep_since_the_adoption_names_the_stale_rows
      report = check("loop-state" => "phase=12\n", "p12-plan.md" => adopted(12),
                     "register.md" => register(row("w-1", "2026-12-29"),
                                               row("w-2", "2026-12-20", "posted, awaiting response",
                                                   repo: "other/repo#3"),
                                               row("w-3", "2026-12-01", "CLOSED 2026-11-30, no reply")))

      refute_predicate report, :clean?
      assert_equal Date.new(2026, 12, 29), report.newest
      assert_match(/newest checked date 2026-12-29 is older than P12's adoption 2026-12-30/, report.findings.first)
      rows = report.findings.drop(1)

      assert_equal 2, rows.size, "the retired row is not named"
      assert_match(%r{\Aregister\.md: w-1 · example/repo#7 — checked 2026-12-29, before the adoption}, rows[0])
      assert_match(%r{\Aregister\.md: w-2 · other/repo#3 — checked 2026-12-20}, rows[1])
    end

    # Without the loop state, the highest-numbered plan doc is the phase.
    def test_the_newest_plan_doc_names_the_phase_without_a_loop_state
      report = check("p9-plan.md" => closed(9), "p10-plan.md" => adopted(10, "2026-12-05T01:00:00Z"),
                     "register.md" => register(row("w-1", "2026-12-04")))

      assert_equal 10, report.phase
      refute_predicate report, :clean?
    end

    # A closed phase is no open phase: nothing to sweep for yet.
    def test_a_closed_phase_skips
      report = check("loop-state" => "phase=11\n", "p11-plan.md" => closed(11),
                     "register.md" => register(row("w-1", "2026-01-01")))

      assert_predicate report, :skipped
      assert_match(/P11 is closed/, report.reason)
    end

    def test_no_boards_no_plan_or_no_watch_list_skips
      assert_predicate check({}), :skipped
      assert_predicate check("register.md" => register(row("w-1", "2026-12-30"))), :skipped
      no_list = check("loop-state" => "phase=12\n", "p12-plan.md" => adopted(12), "register.md" => "# Register\n")

      assert_predicate no_list, :skipped
      assert_match(/no GH watch list/, no_list.reason)
    end

    def test_a_missing_boards_directory_skips
      report = Nabu::Ops::WatchSweepCheck.new(boards_dir: "/nonexistent/boards").run

      assert_predicate report, :skipped
    end
  end
end
