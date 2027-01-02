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

  # must_include_raw compares bytes as printed: a decomposed spelling is not
  # found in composed output, which must_include (NFC on both sides) cannot tell.
  def test_raw_include_tells_a_decomposed_spelling_from_a_composed_one
    decomposed = "tamil\u0331"
    composed = "tami\u1E3B"
    scenario = { "id" => 44, "task" => "as the source writes it", "commands" => ["define x"], "result" => "wrong",
                 "expect" => [{ "must_include_raw" => [decomposed] }] }
    run_set([scenario], { "define x" => ["- #{decomposed},\n", 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 44)
    end
    run_set([scenario], { "define x" => ["- #{composed},\n", 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 44)
    end
    loose = scenario.merge("expect" => [{ "must_include" => [decomposed] }])
    run_set([loose], { "define x" => ["- #{composed},\n", 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 44)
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

  # `links` reads the links journal and the catalog and writes nothing (its
  # one option names another journal to READ), so a scenario's links
  # command runs like any reader's.
  def test_the_links_reader_runs
    scenario = { "id" => 81, "commands" => ["links urn:nabu:suttacentral:sn56.11 --long"],
                 "expect" => [{ "matches" => "urn:nabu:derge-kangyur:toh337\\b(?![^\\n]*not in catalog)" }] }
    out = "→ urn:nabu:derge-kangyur:toh337 — The Sūtra of the Wheel of Dharma [xct] (= suttacentral d337)\n"
    run_set([scenario], { "links urn:nabu:suttacentral:sn56.11 --long" => [out, 1.0] }) do |report, calls|
      assert_equal [%w[links urn:nabu:suttacentral:sn56.11 --long]], calls
      assert_equal "pass", verdict(report, 81)
    end
  end

  def test_a_writing_command_is_never_run
    scenario = { "id" => 22, "commands" => ["lemma λόγος --lang grc", "export lemmas --lang grc --out exports"],
                 "result" => "missing",
                 "expect" => [{ "command" => 1, "matches" => "(?i)per million", "fails_as" => "missing" }] }
    run_set([scenario], { "lemma λόγος --lang grc" => ["raw counts", 1.0] }) do |report, calls|
      assert_equal [%w[lemma λόγος --lang grc]], calls
      assert_equal "missing", verdict(report, 22)
    end

    on_export = scenario.merge("expect" => [{ "command" => 2, "must_include" => "x" }])
    run_set([on_export], { "lemma λόγος --lang grc" => ["raw counts", 1.0] }) do |report, _|
      assert_equal "unverified", verdict(report, 22)
      assert_match(/--out writes/, report.verdicts.first.reasons.join)
    end

    ["sync perseus", "export --format plain", "export passages --format jsonl --lang got",
     "export lemmas --out=elsewhere", "parallels --batch grc"].each do |text|
      writer = { "id" => 61, "commands" => [text], "expect" => [{ "must_include" => "x" }] }
      run_set([writer], {}) do |report, calls|
        assert_empty calls, text
        assert_equal "unverified", verdict(report, 61), text
      end
    end

    flagged = { "id" => 60, "commands" => ["list --export-source-dossiers"], "expect" => [{ "must_include" => "x" }] }
    run_set([flagged], {}) do |report, calls|
      assert_empty calls
      assert_equal "unverified", verdict(report, 60)
    end
  end

  # --save writes the reader's save area, so it runs only with the save
  # gateway pointed at the scenario's own scratch (the environment the
  # gateway honours), and `rerun`, a reader command, reads the set back
  # there; the owner's real save area is never named.
  def test_a_save_runs_only_into_the_scenarios_scratch_and_rerun_reads_it_there
    env = Nabu::SavedSetShelf::DIR_ENV
    seen = []
    run = lambda do |argv, timeout:|
      _ = timeout
      seen << [argv, ENV.fetch(env, nil)]
      text = argv.first == "rerun" ? "library state abc · total: 1 → 1\nunchanged\n" : "urn:a:1 [lat]\nsaved\n"
      Outcome.new(output: text, status: 0, seconds: 0.5, timed_out: false)
    end
    scenario = { "id" => 218, "commands" => ["search Gallia --limit 5 --save x1-gallia", "rerun x1-gallia"],
                 "expect" => [{ "matches" => "(?i)saved" }, { "command" => 2, "matches" => "unchanged" }] }
    previous = ENV.delete(env)
    with_file([scenario]) do |path|
      report = Nabu::Ops::ScenarioRun.new(path: path, runner: run, today: Date.new(2026, 12, 27)).run
      assert_equal "pass", verdict(report, 218)
    end
    assert_equal [%w[search Gallia --limit 5 --save x1-gallia], %w[rerun x1-gallia]], seen.map(&:first)
    dirs = seen.map(&:last).uniq
    assert_equal 1, dirs.size, "the save and the rerun share one save area"
    assert_match(%r{nabu-scenario-[^/]+/saved-sets\z}, dirs.first)
    refute File.exist?(dirs.first), "the scratch save area is gone once the scenario is judged"
    assert_nil ENV.fetch(env, nil), "the environment is restored after the run"
  ensure
    ENV[env] = previous if previous
  end

  def test_rerun_is_a_reader_command_under_the_reader_budget
    assert_includes Nabu::Ops::ScenarioRun::READER_VERBS, "rerun"
  end

  # The runner's reader verbs and the lean boot's reader commands are one
  # list: a new reader command runs here the day it is classified there.
  def test_the_reader_verbs_are_the_reader_commands
    run = Nabu::Ops::ScenarioRun
    names = Nabu::ReaderCommands::NAMES
    assert_empty names - run::READ_VERBS.keys, "a reader command the runner would refuse"
    assert_equal %w[export formulas index runs status], (run::READ_VERBS.keys - names).sort,
                 "a runner verb the reader command list does not name — classify it there"
    assert_empty run::CARD_VERBS - names, "every card is a reader command"
    assert_equal Nabu::CLI::READER_COMMANDS, names
    %w[collocates keywords].each { |verb| assert_includes run::READER_VERBS, verb }
  end

  def test_collocates_and_keywords_run_under_the_reader_budget
    scenario = { "id" => 26, "commands" => ["collocates λόγος --lang grc", "keywords --lang grc --century -4"],
                 "expect" => [{ "must_include" => "λέγω" }, { "command" => 2, "must_include" => "Ἀθηναῖος" }] }
    table = { "collocates λόγος --lang grc" => ["λέγω 12 9.1", 3.5],
              "keywords --lang grc --century -4" => ["Ἀθηναῖος", 1.0] }
    run_set([scenario], table) do |report, calls|
      assert_equal 2, calls.size
      assert_equal "slow", verdict(report, 26), "right, but over the reader budget: it does not pass"
      assert_match(/collocates.*reader budget 3\.0 s/, report.breaches.join("\n"))
    end
  end

  # An export stub: argv must end in --out DIR (the run's scratch);
  # +writer+ (argv, dir, call number) writes the command's files there and
  # returns what it prints.
  def export_runner(seen, writer)
    lambda do |argv, timeout:|
      _ = timeout
      flag, dir = argv.last(2)
      raise "export without a directed --out: #{argv.inspect}" unless flag == "--out"

      seen << [argv[0...-2], dir]
      FileUtils.mkdir_p(dir)
      output = writer.call(argv[0...-2], dir, seen.size)
      Outcome.new(output: output, status: 0, seconds: 1.0, timed_out: false)
    end
  end

  def run_exports(scenarios, writer)
    seen = []
    with_file(scenarios) do |path|
      report = Nabu::Ops::ScenarioRun.new(path: path, runner: export_runner(seen, writer),
                                          today: Date.new(2026, 12, 20)).run
      yield report, seen
    end
  end

  SAMPLE = "export passages --lang lat --stratum century --per-cell 50 --exclude-ocr --seed 7 --format csv"

  def sample_scenario(expect)
    { "id" => 41, "commands" => [SAMPLE, SAMPLE], "expect" => expect }
  end

  # The two files a table export writes; the manifest carries a stamp.
  def sample_writer(rows: %W[urn\na\n urn\na\n], stamps: [1, 2])
    lambda do |_argv, dir, call|
      File.write(File.join(dir, "passage_sample.csv"), rows[call - 1])
      File.write(File.join(dir, "passage_sample.manifest.yml"), "generated_at: #{stamps[call - 1]}\n")
      "passage_sample: 2 rows → #{dir}/passage_sample.csv (in 1s)\n  " \
        "manifest → #{dir}/passage_sample.manifest.yml\n"
    end
  end

  def test_an_export_writes_only_into_a_scratch_directory_the_run_removes
    expect = [{ "matches" => ["(?m)^passage\\w*: [1-9][\\d,]* rows → \\S+\\.csv", "manifest → \\S+manifest\\S*"] }]
    run_exports([sample_scenario(expect)], sample_writer) do |report, seen|
      assert_equal "pass", verdict(report, 41)
      assert_equal 2, seen.size
      assert_equal Shellwords.split(SAMPLE), seen.first.first, "the scenario's own words, --out appended"
      dirs = seen.map(&:last)
      refute_equal dirs.first, dirs.last, "each command writes into a directory of its own"
      dirs.each do |dir|
        assert File.absolute_path?(dir), dir
        refute File.exist?(dir), "the scratch directory is removed once the scenario is judged"
        refute File.exist?(File.dirname(dir)), "and its parent, the scenario's scratch"
      end
      assert_equal [SAMPLE, SAMPLE], report.verdicts.first.commands.map(&:text), "the tally keeps the scenario's text"
    end
  end

  def test_same_files_as_compares_the_written_files_by_name_and_digest
    csv = [{ "command" => 2, "same_files_as" => { "command" => 1, "files" => "*.csv" } }]
    run_exports([sample_scenario(csv)], sample_writer) do |report, _|
      assert_equal "pass", verdict(report, 41)
    end

    every_file = [{ "command" => 2, "same_files_as" => 1 }]
    run_exports([sample_scenario(every_file)], sample_writer) do |report, _|
      assert_equal "wrong", verdict(report, 41), "the manifests differ in their stamp"
      assert_match(/passage_sample\.manifest\.yml differs from command 1's/, report.verdicts.first.reasons.join)
    end
    run_exports([sample_scenario(every_file)], sample_writer(stamps: [1, 1])) do |report, _|
      assert_equal "pass", verdict(report, 41)
    end

    run_exports([sample_scenario(csv)], sample_writer(rows: %W[urn\na\n urn\nb\n])) do |report, _|
      assert_equal "wrong", verdict(report, 41)
      assert_match(/passage_sample\.csv differs from command 1's/, report.verdicts.first.reasons.join)
    end
  end

  def test_same_files_as_wants_files_and_a_run_command
    csv = [{ "command" => 2, "same_files_as" => { "command" => 1, "files" => "*.csv" } }]
    run_exports([sample_scenario(csv)], ->(_argv, _dir, _call) { "nothing written" }) do |report, _|
      assert_equal "wrong", verdict(report, 41)
      assert_match(/wrote no file matching \*\.csv/, report.verdicts.first.reasons.join)
    end

    unrun = { "id" => 42, "commands" => ["export lemmas --out x", SAMPLE],
              "expect" => [{ "command" => 2, "same_files_as" => 1 }] }
    run_exports([unrun], sample_writer) do |report, seen|
      assert_equal 1, seen.size
      assert_equal "unverified", verdict(report, 42)
      assert_match(/command 1: not run: --out writes/, report.verdicts.first.reasons.join)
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
      assert_equal "slow", verdict(report, 12), "a right answer over its budget does not pass"
      assert_equal "slow", verdict(report, 4)
      assert(report.verdicts.all?(&:over_budget))
      assert_equal 2, report.breaches.size
      assert_match(/card budget 2\.0 s/, report.breaches.join("\n"))
      assert_match(/reader budget 3\.0 s/, report.breaches.join("\n"))
      text = Nabu::Ops::ScenarioRun.render(report).join("\n")
      assert_match(/^OVER BUDGET 12\b/, text)
      assert_match(/took 2\.5 s, over the card budget 2\.0 s/, text)
      assert_match(/^OVER BUDGET 4\b/, text)
      assert_match(/do not pass: 12, 4/, Nabu::Ops::ScenarioRun.gate_failure(report))
    end
    run_set([card], { "show urn:x:1" => ["x", 1.5] }) do |report, _|
      assert_equal "pass", verdict(report, 12)
      refute report.verdicts.first.over_budget
      assert_nil Nabu::Ops::ScenarioRun.gate_failure(report)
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

  # `define` prints an overview ("N entries in M dictionaries:" and one
  # indented line per dictionary) before the entries; each entry opens
  # with "<headword> [<lang>] — <dictionary> [<licence>]  <address>".
  DEFINE_OVERVIEW = "19 entries in 13 dictionaries:\n  georges      aqua  —\n  lewis-short  ăqua  —\n\n"
  LEWIS = "ăqua [lat] — A Latin Dictionary (Lewis & Short) [attribution]  urn:nabu:dict:lewis-short:n3259\n\n" \
          "ăqua, ae, f. water\n\nresolved citations:\n  Cic. Off. 1.16 → urn:cts:latinLit:phi0474.phi055:1.16\n\n"
  GEORGES = "aqua [lat] — Handwörterbuch (Georges 1913) [open]  urn:nabu:dict:georges:georges_003952\n\n" \
            "aqua, ae, f. das Wasser\n  vgl. → urn:nabu:dict:lewis-short:n3259\n\n"

  def test_first_entries_skips_the_overview_and_reads_the_entries_by_their_heads
    scenario = { "id" => 42, "commands" => ["define aqua --lang lat --limit 8"], "result" => "wrong",
                 "expect" => [{ "first_entries" => 1, "must_include" => "Lewis & Short" }] }
    run_set([scenario], { "define aqua --lang lat --limit 8" => [DEFINE_OVERVIEW + LEWIS + GEORGES, 1.0] }) do |r, _|
      assert_equal "pass", verdict(r, 42)
    end
    run_set([scenario], { "define aqua --lang lat --limit 8" => [DEFINE_OVERVIEW + GEORGES + LEWIS, 1.0] }) do |r, _|
      assert_equal "wrong", verdict(r, 42), "the overview names lewis-short, but the first entry is Georges"
      assert_match(/"Lewis & Short" not found in the first 1 entr/, Nabu::Ops::ScenarioRun.render(r).join("\n"))
    end
    overview_only = { "define aqua --lang lat --limit 8" => [DEFINE_OVERVIEW, 1.0] }
    run_set([scenario], overview_only) do |report, _|
      assert_equal "wrong", verdict(report, 42), "an overview line is never an entry"
    end
  end

  PARALLELS = "parallels of urn:nabu:sblgnt:matt:4.4 — ΚΑΤΑ ΜΑΘΘΑΙΟΝ\n  " \
              "also held in 14: urn:cts:greekLit:tlg0031.tlg001.cllg-grc1:4.4, … and 11 more (--long)\n"
  DEUT = "urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1:8.3 [grc]  score 0.21 · 9 grams · composed earlier\n  " \
         "ουκ επ αρτω μονω ζησεται ο ανθρωποσ\n    = also 1: urn:cts:greekLit:tlg0527.tlg005.cllg-grc1:8.3\n"

  def parallel_hit(urn) = "#{urn} [grc]  score 0.15 · 8 grams\n  ουκ επ αρτω μονω ζησεται\n"

  def test_address_names_a_passage_whatever_the_edition
    scenario = { "id" => 7, "commands" => ["parallels urn:nabu:sblgnt:matt:4.4"], "result" => "wrong",
                 "expect" => [{ "first_hits" => 5, "address" => "urn:cts:greekLit:tlg0527.tlg005:8.3" }] }
    others = (1..5).map { |n| parallel_hit("urn:cts:greekLit:tlg2042.tlg01#{n}.cllg-grc1:96") }.join
    command = "parallels urn:nabu:sblgnt:matt:4.4"
    run_set([scenario], { command => [PARALLELS + DEUT + others, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 7)
    end
    run_set([scenario], { command => [PARALLELS + others + DEUT, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 7), "at rank six the passage is outside the first five hits"
      text = Nabu::Ops::ScenarioRun.render(report).join("\n")
      assert_match(/urn:cts:greekLit:tlg0527\.tlg005:8\.3 heads none of the first 5 hit/, text)
    end
    near_misses = %w[urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1:8.30 urn:cts:greekLit:tlg0527.tlg0050.x:8.3
                     urn:cts:latinLit:tlg0527.tlg005.x:8.3].map { |urn| parallel_hit(urn) }.join
    run_set([scenario], { command => [PARALLELS + near_misses, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 7), "8.30, tlg0050 and another namespace are other places"
    end
    also_only = "#{PARALLELS}#{parallel_hit('urn:x:1')}    = also 1: urn:cts:greekLit:tlg0527.tlg005.cllg-grc1:8.3\n"
    run_set([scenario], { command => [also_only, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 7), "a copy listed under a hit is not a hit"
    end
  end

  def test_address_reads_dictionary_entries_and_a_list_needs_every_address
    one = { "id" => 42, "commands" => ["define aqua"],
            "expect" => [{ "first_entries" => 1, "address" => "urn:nabu:dict:lewis-short" }] }
    run_set([one], { "define aqua" => [DEFINE_OVERVIEW + LEWIS + GEORGES, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 42)
    end
    run_set([one], { "define aqua" => [DEFINE_OVERVIEW + GEORGES + LEWIS, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 42), "a cross-reference inside Georges's entry opens no entry"
    end
    both = one.merge("expect" => [{ "address" => %w[urn:nabu:dict:lewis-short urn:nabu:dict:ducange] }])
    run_set([both], { "define aqua" => [DEFINE_OVERVIEW + LEWIS + GEORGES, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 42)
    end
  end

  # concord right-justifies the left context so the keyword starts in
  # one column (40 cells here) and closes each line with "urn [lang]".
  KWIC_ALIGNED = "#{' ' * 36}εἰς μῆνιν.          urn:cts:greekLit:tlg0541.tlg039.x:754.2 [grc]\n" \
                 "#{' ' * 40}Μῆνιν ἄει           urn:nabu:dclp:61110:1 [grc]\n" \
                 "2 lines (KWIC; keyword in pristine text, corpus order)\n".freeze
  KWIC_DRIFTING = "…τὸ ὅτου ἔξωθεν τὸ ἕνεκα, ἀλλὰ πρὸς τὸ μῆνιν ἐστίν.  urn:cts:greekLit:tlg5037.tlg005.x:698 [grc]\n" \
                  "#{' ' * 40}Μῆνιν ἄει           urn:nabu:dclp:61110:1 [grc]\n".freeze

  def test_column_matches_wants_one_shared_column_across_the_entry_lines
    scenario = { "id" => 3, "commands" => ["concord μῆνιν --lang grc --limit 10"],
                 "expect" => [{ "column_matches" => "[Μμ]ῆνιν" }] }
    command = "concord μῆνιν --lang grc --limit 10"
    run_set([scenario], { command => [KWIC_ALIGNED, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 3), "the footer line is not an entry and needs no keyword"
    end
    run_set([scenario], { command => [KWIC_DRIFTING, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 3)
      assert_match(%r{no column holds /\[Μμ\]ῆνιν/ on every one of 2 entr},
                   Nabu::Ops::ScenarioRun.render(report).join("\n"))
    end
    run_set([scenario], { command => ["no matches\n", 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 3), "no entry lines is no column"
    end
  end

  def test_column_matches_counts_display_cells
    wide = "        道可道 urn:nabu:x:1 [lzh]\n      名名可名 urn:nabu:x:2 [lzh]\n"
    scenario = { "id" => 61, "commands" => ["concord 道"], "expect" => [{ "column_matches" => "[道名]可" }] }
    run_set([scenario], { "concord 道" => [wide, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 61), "a Han character is two cells wide"
    end
  end

  # A concordance line may close with tags after "urn [lang]": a source's
  # text quality ([transcribed], [raw-ocr]; none for edited text), a
  # lemma row's tier ([silver]) and the sense lane's "  (lemma)".
  KWIC_TAGGED = "#{' ' * 40}王　どうだ？                                urn:nabu:aozora:001126:140 [jpn] [transcribed]\n" \
                "#{' ' * 34}…其所之王曰善                            urn:nabu:x:2 [lzh] [raw-ocr]\n" \
                "#{' ' * 38}大王何必曰利                              urn:nabu:x:3 [lzh]\n" \
                "#{' ' * 38}先王之道                                  urn:nabu:x:4 [lzh] [silver] [raw-ocr]\n" \
                "#{' ' * 38}王者                                      urn:nabu:x:5 [lzh]  (王)\n" \
                "5 lines of at least 2,001 matching passages (KWIC; keyword in pristine text; corpus order)\n".freeze

  def test_first_entries_reads_concordance_lines_closed_by_their_tags
    scenario = { "id" => 301, "commands" => ["concord 王 --limit 10"],
                 "expect" => [{ "first_entries" => 5, "matches" => ["王", 'urn:\S+'],
                                "address" => %w[urn:nabu:aozora:001126:140 urn:nabu:x:2 urn:nabu:x:3
                                                urn:nabu:x:4 urn:nabu:x:5] }] }
    run_set([scenario], { "concord 王 --limit 10" => [KWIC_TAGGED, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 301), Nabu::Ops::ScenarioRun.render(report).join("\n")
    end
    columns = { "id" => 3, "commands" => ["concord 王"], "expect" => [{ "column_matches" => "王" }] }
    aligned = KWIC_TAGGED.lines.values_at(0, 2, 3).join
    run_set([columns], { "concord 王" => [aligned, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 3), "a tagged line is an entry line of the keyword column"
    end
  end

  # The token query prints a KWIC line closed by "urn [lang]" (and a
  # [silver] tier), with the matched words' analysis indented under it.
  TOKEN_HITS = "…stwa jah hauhjaina attan izwarana þana ⟪in himinam⟫.  urn:nabu:proiel:gothic-nt:46819 [got]\n    " \
               "in: in ADP; himinam: himins NOUN number=plur|gender=masc|case=dat\n" \
               "… ei wairþaiþ sunjus attins izwaris þis ⟪in himinam⟫, unte…  " \
               "urn:nabu:proiel:gothic-nt:46867 [got] [silver]\n    " \
               "in: in ADP; himinam: himins NOUN number=plur|gender=masc|case=dat\n" \
               "2 lines (token pattern; the scope's annotated passages in passage order)\n"

  def test_first_hits_reads_token_query_lines_with_their_analysis
    command = "search --tokens x --lang got --limit 2"
    first = { "id" => 9, "commands" => [command],
              "expect" => [{ "first_hits" => 1, "must_include" => "46819", "matches" => "case=dat",
                             "must_not_include" => "nothing" }] }
    run_set([first], { command => [TOKEN_HITS, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 9), Nabu::Ops::ScenarioRun.render(report).join("\n")
    end
    second = { "id" => 9, "commands" => [command], "expect" => [{ "first_hits" => 1, "must_include" => "46867" }] }
    run_set([second], { command => [TOKEN_HITS, 1.0] }) do |report, _|
      assert_equal "wrong", verdict(report, 9), "the second line is outside the first hit"
    end
    both = { "id" => 9, "commands" => [command],
             "expect" => [{ "first_entries" => 2, "address" => %w[urn:nabu:proiel:gothic-nt:46867] }] }
    run_set([both], { command => [TOKEN_HITS, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 9)
    end
  end

  # A search hit's address line may close with its labels, the text
  # quality last ("  · Latin · open · raw-ocr").
  def test_first_hits_reads_search_hits_closed_by_their_labels
    output = "urn:nabu:x:1 [lat]  · Latin · 1450 · open · raw-ocr\n  in principio erat verbum\n" \
             "urn:nabu:x:2 [lat]  · Latin · open · transcribed\n  et verbum erat apud deum\n2 hits (ranked)\n"
    scenario = { "id" => 8, "commands" => ["search verbum"],
                 "expect" => [{ "first_hits" => 2, "address" => %w[urn:nabu:x:1 urn:nabu:x:2],
                                "matches" => "apud" }] }
    run_set([scenario], { "search verbum" => [output, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 8), Nabu::Ops::ScenarioRun.render(report).join("\n")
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

  # The run is a gate, like the test suite: any scenario of the run that
  # does not pass — wrong, cannot be asked, slow, unverified — stops it,
  # whatever the verdict the file recorded before.
  def test_any_scenario_that_does_not_pass_stops_the_gate
    table = { "search μῆνιν ἄειδε --limit 5" => [OTHER + HIT, 1.0], "signs x" => ["", 1.0],
              "place Segesta" => ["Segesta", 7.2] }
    wrong = first_hit_scenario(recorded: "wrong")
    missing = { "id" => 26, "commands" => [], "result" => "missing" }
    unverified = { "id" => 9, "commands" => ["signs x"], "result" => "unverified" }
    slow = { "id" => 20, "commands" => ["place Segesta"], "result" => "slow",
             "expect" => [{ "matches" => "Segesta", "max_seconds" => 2 }] }
    [wrong, missing, unverified, slow].each do |scenario|
      run_set([scenario], table) do |report, _|
        stop = Nabu::Ops::ScenarioRun.gate_failure(report)
        refute_nil stop, "a #{scenario['result']} scenario recorded as such still stops the gate"
        assert_match(/1 scenario\(s\) do not pass: #{scenario['id']}\b/, stop)
        label = { "wrong" => "WRONG", "missing" => "CANNOT ASK", "unverified" => "UNVERIFIED",
                  "slow" => "SLOW" }.fetch(scenario["result"])
        assert_match(/^#{label}\s+#{scenario['id']}\b/, Nabu::Ops::ScenarioRun.render(report).join("\n"))
      end
    end
    run_set([first_hit_scenario], { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }) do |report, _|
      assert_nil Nabu::Ops::ScenarioRun.gate_failure(report)
    end
  end

  def test_a_run_restricted_to_ids_stops_by_the_same_rule_over_the_ids_run
    scenarios = [first_hit_scenario, { "id" => 26, "commands" => [] }]
    table = { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }
    run_set(scenarios, table, ids: ["1"]) do |report, _|
      assert_nil Nabu::Ops::ScenarioRun.gate_failure(report)
    end
    run_set(scenarios, table, ids: ["26"]) do |report, _|
      assert_match(/do not pass: 26/, Nabu::Ops::ScenarioRun.gate_failure(report))
    end
  end

  # The id list a gate run names takes commas as well as spaces (and the
  # older ; and +); nothing named means every scenario.
  def test_the_id_list_takes_commas_and_spaces
    assert_equal %w[182 183 184], Nabu::Ops::ScenarioRun.parse_ids("182,183,184")
    assert_equal %w[182 183 184], Nabu::Ops::ScenarioRun.parse_ids("182, 183 184")
    assert_equal %w[1 2 3], Nabu::Ops::ScenarioRun.parse_ids("1;2+3")
    assert_nil Nabu::Ops::ScenarioRun.parse_ids(nil)
    assert_nil Nabu::Ops::ScenarioRun.parse_ids(" , ")
  end

  # A run whose ids select nothing is not a clean run: it stops the gate
  # with a plain message, and the report never says "every one of the 0".
  def test_a_run_that_selects_no_scenario_stops_with_a_plain_message
    run_set([first_hit_scenario], { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }, ids: ["182,183"]) do |report, _|
      stop = Nabu::Ops::ScenarioRun.gate_failure(report)
      refute_nil stop
      assert_match(/no scenario of .* has the id\(s\) 182,183/, stop)
      text = Nabu::Ops::ScenarioRun.render(report).join("\n")
      refute_match(/every one of the 0/, text)
      assert_match(/no scenario selected/, text)
    end
  end

  def test_an_absent_file_does_not_stop_the_gate
    report = Nabu::Ops::ScenarioRun.new(path: "/nonexistent/scenarios.yml", runner: ->(*) { flunk }).run
    assert_nil Nabu::Ops::ScenarioRun.gate_failure(report)
  end

  def test_the_report_names_what_does_not_pass_before_the_tally_and_offers_no_comfort
    passing = first_hit_scenario(recorded: "pass").merge("id" => 2, "task" => "still right")
    broken = first_hit_scenario(recorded: "wrong").merge("id" => 3, "task" => "broken",
                                                         "expect" => [{ "must_include" => "absent" }])
    run_set([passing, broken], { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }) do |report, _|
      lines = Nabu::Ops::ScenarioRun.render(report)
      stop = lines.index { |line| line.include?("do not pass") }
      named = lines.index { |line| line.match?(/WRONG\s+3\b/) }
      tally = lines.index { |line| line.include?("pass 1 · wrong 1") }
      refute_nil stop
      assert_operator stop, :<, named
      assert_operator named, :<, tally
      assert_match(/1 of 2 scenario\(s\) do not pass/, lines[stop])
      text = lines.join("\n")
      refute_match(/nothing that passed before/i, text)
      refute_match(/no longer pass/i, text)
    end
    run_set([passing], { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }) do |report, _|
      assert_match(/every one of the 1 scenario\(s\) run passes/, Nabu::Ops::ScenarioRun.render(report).join("\n"))
    end
  end

  def test_a_rewritten_scenario_is_accepted_and_counted
    rewritten = first_hit_scenario(recorded: "pass").merge("rewritten" => "2026-12-27, for a like task")
    run_set([rewritten, first_hit_scenario.merge("id" => 4)],
            { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }) do |report, _|
      assert_equal "pass", verdict(report, 1)
      assert_equal ["1"], report.rewritten.map(&:id)
      assert_match(/1 scenario\(s\) re-written for a like task: 1\b/,
                   Nabu::Ops::ScenarioRun.render(report).join("\n"))
      assert_nil Nabu::Ops::ScenarioRun.gate_failure(report)
    end
  end

  # The local front end (`nabu server`): curl/lsof commands against
  # http://127.0.0.1:PORT/ run as argv through the program runner, against
  # ONE server the run starts (here a stub yielding a port) and stops.
  def front_end(port, log)
    lambda do |&block|
      log << :start
      block.call(port)
    ensure
      log << :stop
    end
  end

  def run_front(scenarios, table, port: 4711, cli: {}, **options)
    log = []
    with_file(scenarios) do |path|
      run, cli_calls = runner(cli)
      program, calls = runner(table)
      report = Nabu::Ops::ScenarioRun.new(path: path, runner: run, program_runner: program,
                                          front_end: front_end(port, log), today: Date.new(2026, 12, 25),
                                          **options).run
      yield report, calls, log, cli_calls
    end
  end

  SHOW_CURL = "curl -s -X POST -H 'Content-Type: application/json' " \
              "-d '{\"urn\":\"urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1\"}' http://127.0.0.1:PORT/api/show"
  SHOW_ARGV = ["curl", "-s", "-X", "POST", "-H", "Content-Type: application/json", "-d",
               '{"urn":"urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1"}', "http://127.0.0.1:4711/api/show"].freeze
  SHOW_JSON = '{"urn":"urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1","text":"μῆνιν ἄειδε","author":"Homer"}'

  def show_scenario(expect = [{ "must_include" => "Homer" }])
    { "id" => 105, "commands" => [SHOW_CURL], "expect" => expect }
  end

  def test_front_end_commands_run_as_argv_against_one_started_server_with_port_filled_in
    show = show_scenario([{ "must_include" => "Homer", "matches" => ["(?i)μῆνιν ἄειδε", "tlg0012"] }])
    code = ["%", "{http_code}"].join # curl's own write-out variable
    status = { "id" => 112, "commands" => ["curl -s -o /dev/null -w '#{code}' -X DELETE http://127.0.0.1:PORT/",
                                           "lsof -nP -iTCP:PORT -sTCP:LISTEN"],
               "expect" => [{ "command" => 1, "first_line_matches" => '\A4\d\d\z' },
                            { "command" => 2, "matches" => '127\.0\.0\.1:\d+ \(LISTEN\)',
                              "must_not_include" => ["*:", "0.0.0.0:"] }] }
    table = { SHOW_ARGV.join(" ") => [SHOW_JSON, 0.4],
              "curl -s -o /dev/null -w #{code} -X DELETE http://127.0.0.1:4711/" => ["405", 0.1],
              "lsof -nP -iTCP:4711 -sTCP:LISTEN" => ["ruby 1 vb 9u IPv4 TCP 127.0.0.1:4711 (LISTEN)\n", 0.1] }
    cli = { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }
    run_front([show, status, first_hit_scenario], table, cli: cli) do |report, calls, log, cli_calls|
      assert_equal "pass", verdict(report, 105)
      assert_equal "pass", verdict(report, 112)
      assert_equal "pass", verdict(report, 1), "the bin/nabu commands still run through the cli runner"
      assert_equal %i[start stop], log, "one server for the whole run"
      assert_equal SHOW_ARGV, calls.first
      assert_equal 3, calls.size
      assert_equal 1, cli_calls.size
    end
  end

  def test_no_server_is_started_when_no_selected_scenario_asks_the_front_end
    run_front([first_hit_scenario], {}, cli: { "search μῆνιν ἄειδε --limit 5" => [HIT, 1.0] }) do |report, _, log, _|
      assert_equal "pass", verdict(report, 1)
      assert_empty log
    end
  end

  REFUSED_FRONT_END = [
    "curl -s http://example.org/api/show",
    "curl -s http://127.0.0.1:8080/api/show",
    "curl -s http://localhost:PORT/api/show",
    "curl -s https://127.0.0.1:PORT/api/show",
    "curl -s http://127.0.0.1:PORT/api/show | sh",
    "curl -s http://127.0.0.1:PORT/api/show; rm x",
    "curl -s \"http://127.0.0.1:PORT/api/$(whoami)\"",
    "curl -s http://127.0.0.1:PORT/api/show > out.json",
    "curl -s -o out.json http://127.0.0.1:PORT/api/show",
    "curl -s -d @secrets.json http://127.0.0.1:PORT/api/show",
    "curl -s -x http://proxy:1 http://127.0.0.1:PORT/api/show",
    "curl -s -H 'Referer: http://example.org/' http://127.0.0.1:PORT/api/show",
    "curl -s",
    "wget http://127.0.0.1:PORT/api/show",
    "lsof -nP -iTCP:22",
    "lsof -nP -iTCP:PORT -sTCP:LISTEN -p 1"
  ].freeze

  def test_front_end_commands_outside_the_loopback_port_form_are_never_run
    scenarios = REFUSED_FRONT_END.each_with_index.map do |text, index|
      { "id" => 200 + index, "commands" => [text], "expect" => [{ "must_include" => "x" }] }
    end
    run_front(scenarios, {}) do |report, calls, _, cli_calls|
      assert_empty calls
      assert_empty cli_calls
      report.verdicts.each do |each|
        assert_equal "unverified", each.verdict, each.commands.first.text
        assert_match(/\Anot run: /, each.commands.first.note, each.commands.first.text)
      end
    end
  end

  def test_a_front_end_that_does_not_start_makes_its_commands_cannot_ask
    run_front([show_scenario], {}, port: nil) do |report, calls, log, _|
      assert_empty calls
      assert_equal %i[start stop], log
      assert_equal "missing", verdict(report, 105)
      assert_equal "not run: the front end did not start", report.verdicts.first.commands.first.note
      assert_match(/front end did not start/, Nabu::Ops::ScenarioRun.render(report).join("\n"))
    end
  end

  def test_without_a_front_end_its_commands_are_not_run
    run_set([show_scenario], {}) do |report, calls|
      assert_empty calls
      assert_equal "unverified", verdict(report, 105)
    end
  end

  def test_the_server_is_stopped_when_the_run_fails
    log = []
    with_file([show_scenario]) do |path|
      boom = ->(_argv, timeout:) { raise Nabu::Error, "curl went away (#{timeout})" }
      assert_raises(Nabu::Error) do
        Nabu::Ops::ScenarioRun.new(path: path, runner: boom, program_runner: boom, front_end: front_end(4711, log)).run
      end
    end
    assert_equal %i[start stop], log
  end

  # The live starter, against a stand-in bin/nabu (no real server): the
  # port comes from the server's own first line; no such line → nil.
  def with_stand_in(script)
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "bin"))
      File.write(File.join(root, "bin", "nabu"), script)
      yield root
    end
  end

  def test_the_live_front_end_reads_the_port_from_the_server_line_and_stops_it
    script = "abort 'bad argv' unless ARGV == %w[server --port 0 --no-browser]\n$stdout.sync = true\n" \
             "puts 'Nabu Server 1.2.3 — http://127.0.0.1:54321/'\nputs 'Read-only.'\nsleep 30\n"
    with_stand_in(script) do |root|
      seen = []
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Nabu::Ops::ScenarioRun.front_end(root: root, within: 10).call { |port| seen << port }
      assert_equal [54_321], seen
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 10, "stopped, not waited out"
    end
  end

  def test_the_live_front_end_that_never_announces_itself_yields_nil
    with_stand_in("warn 'server: the catalog is locked'\nexit 1\n") do |root|
      seen = []
      Nabu::Ops::ScenarioRun.front_end(root: root, within: 5).call { |port| seen << port }
      assert_equal [nil], seen
    end
    with_stand_in("sleep 30\n") do |root|
      seen = []
      Nabu::Ops::ScenarioRun.front_end(root: root, within: 0.5).call { |port| seen << port }
      assert_equal [nil], seen
    end
  end

  def test_front_end_routes_carry_the_budget_of_their_tool
    run_front([show_scenario], { SHOW_ARGV.join(" ") => [SHOW_JSON, 2.5] }) do |report, _, _, _|
      assert_equal "slow", verdict(report, 105), "a route over its tool's card budget does not pass"
      assert_match(/105 command 1 .* over the card budget 2\.0 s/, report.breaches.join("\n"))
    end
    run_front([show_scenario], { SHOW_ARGV.join(" ") => [SHOW_JSON, 12.0] }) do |report, _, _, _|
      assert_equal "slow", verdict(report, 105)
    end
  end
end
