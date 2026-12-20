# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "yaml"
require "nabu/ops/scenario_run"

# The task-scenario set as a gate instrument: each scenario's commands run
# one at a time (here through a stubbed runner — no live library), the
# output is held against the scenario's machine-checkable `expect:`, the
# budgets are applied, and the tally names every scenario that does not
# pass, plus every verdict that moved from the one the file records.
class ScenarioRunTest < Minitest::Test
  Outcome = Nabu::Ops::ScenarioRun::Outcome

  # A runner stub: command text → [output, seconds] (or :timeout).
  def runner(table)
    calls = []
    run = lambda do |argv, timeout:|
      calls << argv
      key = argv.join(" ")
      answer = table.fetch(key) { raise "unexpected command #{key}" }
      if answer == :timeout
        Outcome.new(output: "partial", status: 1, seconds: timeout, timed_out: true)
      else
        output, seconds = answer
        Outcome.new(output: output, status: 0, seconds: seconds, timed_out: false)
      end
    end
    [run, calls]
  end

  def with_file(scenarios)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "scenarios.yml")
      File.write(path, { "scenarios" => scenarios }.to_yaml)
      yield path
    end
  end

  def run_set(scenarios, table, **options)
    with_file(scenarios) do |path|
      run, calls = runner(table)
      report = Nabu::Ops::ScenarioRun.new(path: path, runner: run, today: Date.new(2026, 12, 20), **options).run
      yield report, calls
    end
  end

  def verdict(report, id) = report.verdicts.find { |each| each.id == id.to_s }.verdict

  HIT = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 [grc]\n  μῆνιν ἄειδε θεὰ\n"
  OTHER = "urn:nabu:glaux:1168-001:1027791 [grc]\n  \" [μῆνιν] ἄειδε θεά\".\n"

  def first_hit_scenario(recorded: "wrong")
    { "id" => 1, "persona" => "philologist", "task" => "Iliad 1.1 first",
      "commands" => ['search "μῆνιν ἄειδε" --limit 5'], "result" => recorded,
      "expect" => [{ "first_hits" => 1, "matches" => 'tlg0012\.tlg001\.[\w-]+:1\.1\b' }] }
  end

  def test_a_right_answer_passes_and_a_wrong_one_is_named
    run_set([first_hit_scenario], { "search μῆνιν ἄειδε --limit 5" => [HIT + OTHER, 1.0] }) do |report, calls|
      assert_equal "pass", verdict(report, 1)
      assert_equal [["search", "μῆνιν ἄειδε", "--limit", "5"]], calls
    end

    run_set([first_hit_scenario], { "search μῆνιν ἄειδε --limit 5" => [OTHER + HIT, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 1)
      text = Nabu::Ops::ScenarioRun.render(report).join("\n")
      assert_match(/WRONG\s+1\b.*Iliad 1\.1 first/, text)
      assert_match(/does not match/, text)
    end
  end

  def test_include_exclude_and_first_line_checks
    scenario = { "id" => 43, "task" => "μῆνις", "commands" => ["define μῆνις --lang grc --limit 2"],
                 "result" => "wrong",
                 "expect" => [{ "must_include" => "wrath", "must_not_include" => ["Mènis"],
                                "first_line_matches" => "μῆνις" }] }
    good = "μῆνις [grc] — LSJ\n  wrath\n"
    run_set([scenario], { "define μῆνις --lang grc --limit 2" => [good, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 43)
    end
    run_set([scenario], { "define μῆνις --lang grc --limit 2" => ["μῆνις [grc]\nMènis, roi\nwrath\n", 1.0] }) do |r, _|
      assert_equal "wrong", verdict(r, 43)
    end
    run_set([scenario], { "define μῆνις --lang grc --limit 2" => ["x\nμῆνις wrath\n", 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 43)
    end
  end

  def test_texts_compare_in_nfc
    decomposed = "wrath of ph₂tér"
    scenario = { "id" => 31, "commands" => ["etym pater --lang lat"],
                 "expect" => [{ "must_include" => "ph₂tér" }] }
    run_set([scenario], { "etym pater --lang lat" => [decomposed, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 31)
    end
  end

  def test_a_scenario_with_no_command_is_missing_and_a_failed_capability_check_too
    none = { "id" => 26, "task" => "collocates", "commands" => [], "result" => "missing" }
    asked = { "id" => 51, "task" => "tulit", "commands" => ["lemma tulit --lang lat"], "result" => "missing",
              "expect" => [{ "must_include" => "fero", "fails_as" => "missing" }] }
    run_set([none, asked], { "lemma tulit --lang lat" => ["not attested in the lemma rollup", 1.0] }) do |report, _|
      assert_equal "missing", verdict(report, 26)
      assert_equal "missing", verdict(report, 51)
      assert_empty report.changed
    end
  end

  def test_no_expectation_is_unverified_never_pass_and_is_not_compared
    scenario = { "id" => 9, "task" => "signs", "commands" => ["signs urn:nabu:cdli:p469841"], "result" => "pass" }
    run_set([scenario], { "signs urn:nabu:cdli:p469841" => ["𒈗 LUGAL U+12217", 1.0] }) do |report, calls|
      assert_equal "unverified", verdict(report, 9)
      assert_equal 1, calls.size, "the command still runs, for the budgets"
      assert_empty report.changed
      assert_equal ["9"], report.unexpected.map(&:id)
    end
  end

  def test_a_writing_command_is_never_run
    scenario = { "id" => 22, "commands" => ["lemma λόγος --lang grc", "export lemmas --lang grc"],
                 "result" => "missing",
                 "expect" => [{ "command" => 1, "matches" => "(?i)per million", "fails_as" => "missing" }] }
    run_set([scenario], { "lemma λόγος --lang grc" => ["raw counts", 1.0] }) do |report, calls|
      assert_equal [%w[lemma λόγος --lang grc]], calls
      assert_equal "missing", verdict(report, 22)
    end

    on_export = scenario.merge("expect" => [{ "command" => 2, "must_include" => "x" }])
    run_set([on_export], { "lemma λόγος --lang grc" => ["raw counts", 1.0] }) do |report, _|
      assert_equal "unverified", verdict(report, 22)
    end

    flagged = { "id" => 60, "commands" => ["list --export-source-dossiers"], "expect" => [{ "must_include" => "x" }] }
    run_set([flagged], {}) do |report, calls|
      assert_empty calls
      assert_equal "unverified", verdict(report, 60)
    end
  end

  def test_over_the_ceiling_or_killed_is_slow_and_budget_breaches_are_listed
    right = { "id" => 30, "commands" => ['cognates "LUKE 14.34"'], "result" => "slow",
              "expect" => [{ "must_include" => "salt" }] }
    run_set([right], { "cognates LUKE 14.34" => ["salt sal", 13.6] }) do |report, _|
      assert_equal "slow", verdict(report, 30)
      assert(report.breaches.any? { |line| line.include?("30") && line.include?("10.0 s ceiling") })
    end

    killed = { "id" => 35, "commands" => ["search --loans grc --limit 3"], "result" => "slow",
               "expect" => [{ "matches" => '\p{Coptic}' }] }
    run_set([killed], { "search --loans grc --limit 3" => :timeout }, timeout: 120) do |report, _|
      assert_equal "slow", verdict(report, 35)
      assert_match(/killed at the 120 s ceiling/, Nabu::Ops::ScenarioRun.render(report).join("\n"))
    end

    card = { "id" => 12, "commands" => ["show urn:x:1"], "expect" => [{ "must_include" => "x" }] }
    reader = { "id" => 4, "commands" => ["search x"], "expect" => [{ "must_include" => "x" }] }
    run_set([card, reader], { "show urn:x:1" => ["x", 2.5], "search x" => ["x", 3.5] }) do |report, _|
      assert_equal "pass", verdict(report, 12), "a budget breach under the ceiling is listed, not a verdict"
      assert_equal "pass", verdict(report, 4)
      assert_equal 2, report.breaches.size
      assert_match(/card budget 2\.0 s/, report.breaches.join("\n"))
      assert_match(/reader budget 3\.0 s/, report.breaches.join("\n"))
    end
  end

  def test_a_per_command_max_seconds_makes_a_right_answer_slow
    scenario = { "id" => 20, "commands" => ["place Segesta"],
                 "expect" => [{ "matches" => "Segesta", "max_seconds" => 2 }] }
    run_set([scenario], { "place Segesta" => ["Segesta", 7.2] }) do |report, _|
      assert_equal "slow", verdict(report, 20)
    end
  end

  def test_the_changed_list_and_a_regression_from_pass
    passing = first_hit_scenario(recorded: "pass")
    fixed = first_hit_scenario(recorded: "wrong").merge("id" => 2)
    table = { "search μῆνιν ἄειδε --limit 5" => [OTHER + HIT, 1.0] }
    run_set([passing], table) do |report, _|
      assert_equal([%w[1 pass wrong]], report.changed.map { |each| [each.id, each.recorded, each.verdict] })
      assert_equal ["1"], report.regressed.map(&:id)
      assert_match(/CHANGED\s+1\s+pass → wrong/, Nabu::Ops::ScenarioRun.render(report).join("\n"))
    end
    run_set([fixed], { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }) do |report, _|
      assert_equal([%w[2 wrong pass]], report.changed.map { |each| [each.id, each.recorded, each.verdict] })
      assert_empty report.regressed
    end
  end

  def test_the_tally_counts_every_verdict_and_ids_select
    scenarios = [first_hit_scenario, { "id" => 26, "commands" => [] }, { "id" => 9, "commands" => ["signs x"] }]
    run_set(scenarios, { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0], "signs x" => ["", 1.0] }) do |report, _|
      assert_equal({ "pass" => 1, "wrong" => 0, "missing" => 1, "slow" => 0, "unverified" => 1 }, report.tally)
      assert_match(/pass 1 · wrong 0 · missing 1 · slow 0 · unverified 1/,
                   Nabu::Ops::ScenarioRun.render(report).join("\n"))
    end
    run_set(scenarios, { "signs x" => ["", 1.0] }, ids: ["9"]) do |report, calls|
      assert_equal ["9"], report.verdicts.map(&:id)
      assert_equal 1, calls.size
    end
  end

  def test_an_unknown_expect_key_is_unverified_and_named
    scenario = { "id" => 7, "commands" => ["parallels x"], "expect" => [{ "must_includ" => "x" }] }
    run_set([scenario], { "parallels x" => ["x", 1.0] }) do |report, _|
      assert_equal "unverified", verdict(report, 7)
      assert_match(/unknown expect key must_includ/, Nabu::Ops::ScenarioRun.render(report).join("\n"))
    end
  end

  def test_the_expectation_file_is_never_written
    with_file([first_hit_scenario]) do |path|
      before = File.read(path)
      run, = runner({ "search μῆνιν ἄειδε --limit 5" => [OTHER, 1.0] })
      Nabu::Ops::ScenarioRun.new(path: path, runner: run).run
      assert_equal before, File.read(path)
    end
  end

  def test_an_absent_file_skips
    report = Nabu::Ops::ScenarioRun.new(path: "/nonexistent/scenarios.yml", runner: ->(*) { flunk }).run
    assert report.skipped
    assert_equal ["scenarios:run — no scenario file at /nonexistent/scenarios.yml; skipped"],
                 Nabu::Ops::ScenarioRun.render(report)
  end

  def test_the_dated_tally_file_and_its_board_row
    run_set([first_hit_scenario, { "id" => 26, "commands" => [] }],
            { "search μῆνιν ἄειδε --limit 5" => [OTHER, 1.0] }) do |report, _|
      Dir.mktmpdir do |dir|
        written = Nabu::Ops::ScenarioRun.write_tally(report, out: dir, gate: "the gate")
        assert_equal File.join(dir, "scenario-tally-2026-12-20.yml"), written
        data = YAML.safe_load_file(written)
        assert_equal "2026-12-20", data["date"]
        assert_equal 1, data["tally"]["wrong"]
        assert_equal "wrong", data["scenarios"].first["verdict"]

        exact = File.join(dir, "elsewhere.yml")
        assert_equal exact, Nabu::Ops::ScenarioRun.write_tally(report, out: exact)
      end
      row = Nabu::Ops::ScenarioRun.board_row(report, gate: "the gate")
      assert_equal "| 2026-12-20 | the gate | 0 | 1 | 1 | 0 | 0 | wrong: 1; missing: 26 |", row
    end
  end
end
