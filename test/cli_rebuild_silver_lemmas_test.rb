# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu rebuild` projects the local-lemmas shelf itself (owner ruling
# 2026-12-30: a rebuild takes care of everything). The full run drops the
# index, the indexer only announces the shelf, and the command then runs
# every lane through the pass `lemma-enrich LANG --index-only` runs — as
# stages of the run: priced in the preflight, narrated in the run log,
# recorded in the ledger, fatal when they fail. An incremental run
# projects again only the lanes it dropped rows of.
#
# The library is the suite's rig (TestAdapter, Greek) as two sources; the
# shelf lemmatizes one passage of each — μῆνιν as μῆνις, θεά as θεά — so
# a replay of one source leaves the other's silver rows standing (the
# live library always keeps lemma rows through a replay).
class CLIRebuildSilverLemmasTest < Minitest::Test
  PASSAGE = "urn:nabu:test_adapter:one:1"
  OTHER = "urn:nabu:test_adapter:three:1"

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def with_library(shelf: true)
    Dir.mktmpdir("nabu-cli-rebuild-silver") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      File.write(File.join(corpus, "two.txt"), "Odyssey\nἄνδρα\n")
      other = File.join(root, "canonical", "other")
      FileUtils.mkdir_p(other)
      File.write(File.join(other, "three.txt"), "Hymn\nθεά\n")
      sources = File.join(root, "sources.yml")
      File.write(sources,
                 "corpus:\n  adapter: TestAdapter\n  wired: true\nother:\n  adapter: TestAdapter\n  wired: true\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      shelve(config) if shelf
      yield config
    end
  end

  # A full run that failed in its projection (a malformed shard), then the
  # shelf mended; the derivation digest reads +digests+ in turn (the run,
  # then the resume) and +outside+ is what changed outside it.
  def with_failed_projection(digests:, outside:)
    original = Nabu::CLI.rebuild_tail_seams
    queue = digests.dup
    Nabu::CLI.rebuild_tail_seams = original.merge(code_digest: -> { queue.shift },
                                                  changed_outside: ->(_sha) { outside })
    with_library(shelf: false) do |config|
      lane = File.join(Nabu::LemmaShelf.dir(config), "grc")
      FileUtils.mkdir_p(lane)
      File.write(File.join(lane, "shard-000001.jsonl"), "{not json\n")
      _out, _err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_equal 1, status
      FileUtils.rm_rf(lane)
      shelve(config)
      yield config
    end
  ensure
    Nabu::CLI.rebuild_tail_seams = original
  end

  def shelve(config)
    records = [[PASSAGE, "corpus", %w[μῆνιν μῆνις NOUN]], [OTHER, "other", %w[θεά θεά NOUN]]].map do |urn, slug, token|
      Nabu::LemmaShelf::Record.new(urn: urn, language: "grc", source: slug, model: "stanza", model_version: "1.14.0",
                                   package: "grc:test", tokens: [token], generated_at: "2026-12-30T00:00:00Z")
    end
    Nabu::LemmaShelf.new(dir: Nabu::LemmaShelf.dir(config)).append_batch!(language: "grc", records: records)
  end

  def silver_rows(config)
    fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
    fulltext[Nabu::Store::Indexer::LEMMA_TABLE].where(tier: "silver").count
  ensure
    fulltext&.disconnect
  end

  def ledger_rows(config, kind:, stage:)
    ledger = Nabu::Store.connect(config.history_path, readonly: true)
    ledger[Nabu::Store::StageTimings::TABLE].where(kind: kind, stage: stage).all
  ensure
    ledger&.disconnect
  end

  def latest_run(config)
    ledger = Nabu::Store.connect(config.history_path, readonly: true)
    ledger[Nabu::Store::RebuildRuns::TABLE].order(Sequel.desc(:id)).first
  ensure
    ledger&.disconnect
  end

  # The run's own part of its log (two runs in one second share a file).
  def log_of(out)
    log = File.read(out[/rebuild log → (\S+)/, 1])
    log[log.rindex("rebuild preflight — read before")..]
  end

  # -- the full rebuild ---------------------------------------------------------

  def test_a_full_rebuild_ends_with_the_shelf_projected_and_lemma_search_finding_it
    with_library do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_nil status, err

      assert_equal 2, silver_rows(config), "the shelf's records landed as silver rows"
      found, _err, search_status = with_config(config) { run_cli(%w[search --lemma μῆνις --lang grc]) }
      assert_nil search_status
      assert_match(/#{Regexp.escape(PASSAGE)} \[grc\] \[silver\]/, found)

      catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
      rollup = catalog[:lemma_rollup].where(grade: "silver").sum(:occurrences).to_i
      catalog.disconnect
      assert_equal 2, rollup, "the projection re-derived the lemma rollup it moved"

      assert_match(/indexed 2 passages \(2 silver rows\)/, out)
      log = log_of(out)
      announced = log.index("silver lemmas: shelf present, NOT projected")
      refute_nil announced, "the indexer's announcement stays as it is"
      following = log[announced..].lines[1]
      assert_match(/note silver lemmas: this rebuild projects the shelf itself .* — grc/, following,
                   "the line right after the announcement says the rebuild projects it next")
      assert_match(/Z  stage silver lemmas grc — projecting the local-lemmas shelf into the index/, log)
      assert_match(/Z  indexed 2 passages \(2 silver rows\)/, log, "the pass's own lines are in the log")
      assert_operator log.index("stage lemma rollups"), :<, log.index("stage silver lemmas grc"),
                      "the projection follows the rollups it re-derives"
      assert_match(/rebuild COMPLETED — .*silver lemmas projected \(grc\), verified: .* — nothing is left to run\n\z/,
                   log)

      rows = ledger_rows(config, kind: "rebuild", stage: "silver_lemmas_grc")
      assert_equal 1, rows.size, "the stage's wall time is recorded for the next plan"
      assert_equal 2, rows.first[:rows]
      run = latest_run(config)
      refute_nil run[:completed_at]
      assert_includes JSON.parse(run[:planned_stages]), "silver_lemmas_grc"
    end
  end

  def test_a_second_rebuild_prices_the_projection_from_the_first
    with_library do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      out, = with_config(config) { run_cli(%w[rebuild --dry-run]) }
      assert_match(/^\s+silver lemmas grc\s+~\d/, out)
    end
  end

  def test_an_absent_shelf_changes_nothing_and_says_so_once
    with_library(shelf: false) do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_nil status, err
      assert_equal 1, out.scan(/silver lemmas: no local-lemmas shelf with any lane at .* — nothing to project/).size
      assert_equal 0, silver_rows(config)
      assert_empty ledger_rows(config, kind: "rebuild", stage: "silver_lemmas_grc")
      log = log_of(out)
      refute_match(/stage silver lemmas/, log)
      refute_match(/silver lemmas projected/, log)
    end
  end

  def test_a_failed_projection_fails_the_run
    with_library(shelf: false) do |config|
      lane = File.join(Nabu::LemmaShelf.dir(config), "grc")
      FileUtils.mkdir_p(lane)
      File.write(File.join(lane, "shard-000001.jsonl"), "{not json\n")
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_equal 1, status
      assert_match(/rebuild: the silver-lemma projection of grc failed — malformed lemma shard/, err)
      log = log_of(out)
      assert_match(/rebuild did NOT complete \(rebuild: the silver-lemma projection of grc failed/, log)
      refute_match(/rebuild COMPLETED/, log)
      run = latest_run(config)
      assert_nil run[:completed_at], "the run row reads incomplete"
      assert_match(/\Afailed in silver_lemmas_grc: /, run[:notes])
      assert_match(%r{every stage before it is built; `bin/nabu rebuild --resume` runs the rest: silver_lemmas_grc, },
                   log)
      assert_match(/, verify, backup only\n\z/, log)
      card = Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir)).all.first
      assert_equal ["finished", 1], [card.state, card.exit_status]
    end
  end

  # The projection failed after the loads, so the run is resumed: the
  # mended shelf is projected, the stages after it run, the same run row
  # completes — and no stage before the failure runs again.
  def test_a_failed_projection_is_resumed_from_where_it_stopped
    with_library(shelf: false) do |config|
      lane = File.join(Nabu::LemmaShelf.dir(config), "grc")
      FileUtils.mkdir_p(lane)
      File.write(File.join(lane, "shard-000001.jsonl"), "{not json\n")
      _out, _err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_equal 1, status
      failed = latest_run(config)

      FileUtils.rm_rf(lane)
      shelve(config)
      out, err, status = with_config(config) { run_cli(%w[rebuild --resume]) }
      assert_nil status, err
      assert_match(/rebuild --resume COMPLETED — .*silver lemmas projected \(grc\), verified: .* — nothing is left/,
                   out)
      assert_equal 2, silver_rows(config)
      log = File.read(out[/rebuild --resume log → (\S+)/, 1])
      log = log[log.rindex(Nabu::CLI::RESUME_HEAD)..]
      refute_match(/stage timeline\b/, log, "a stage the first process finished is not run again")
      refute_match(/stage fulltext index\b/, log)
      assert_match(/stage silver lemmas grc/, log)
      assert_match(/stage verify/, log)
      run = latest_run(config)
      assert_equal failed[:id], run[:id], "the same run row"
      refute_nil run[:completed_at]
      assert_match(/\Averified: /, run[:verdict])
    end
  end

  # A resume is judged by the derivation code's content, not the commit:
  # a change outside the digest (the tail, the command) resumes and is
  # named in one line; a change inside it refuses, saying what to do.
  def test_a_resume_on_code_changed_outside_the_digest_runs_and_says_so
    with_failed_projection(digests: %w[d1 d1], outside: ["lib/nabu/ops/rebuild_tail.rb"]) do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild --resume]) }
      assert_nil status, err
      assert_match(/^resuming on changed code outside the digest: 1 file\(s\)$/, out)
      assert_match(/rebuild --resume COMPLETED/, out)
    end
  end

  def test_a_resume_on_changed_derivation_code_refuses_and_says_what_to_do
    with_failed_projection(digests: %w[d1 d2], outside: []) do |config|
      _out, err, status = with_config(config) { run_cli(%w[rebuild --resume]) }
      assert_equal 1, status
      assert_match(/rebuild --resume: the derivation code changed since the run started .* — put it back to /, err)
      assert_match(/or run `nabu rebuild` to build on the new code/, err)
    end
  end

  # A failed verification ends the log by naming the check that failed
  # and that a resume re-runs only the verification and the backup.
  def test_a_failed_verify_names_its_check_and_what_a_resume_reruns
    verify = Nabu::Ops::RebuildVerify
    report = verify::Report.new(checks: [verify::Check.new(name: "counts", status: :fail, detail: "1 source lost")],
                                census_path: nil, seconds: 0.0)
    original = verify.instance_method(:run!)
    verify.define_method(:run!) { report }
    with_library do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_equal 1, status
      last = log_of(out).lines.last(3).join
      assert_match(/verify FAILED — counts: 1 source lost\n/, last)
      assert_match(/rebuild did NOT complete \(verify: 1 check\(s\) failed — counts .*\) — every stage before it /,
                   last)
      assert_match(%r{`bin/nabu rebuild --resume` runs the rest: verify, backup only\n\z}, last)
    end
  ensure
    verify.define_method(:run!, original)
  end

  def test_resume_refuses_when_there_is_nothing_to_resume
    with_library do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      _out, err, status = with_config(config) { run_cli(%w[rebuild --resume]) }
      assert_equal 1, status
      assert_match(/rebuild --resume: the latest full rebuild completed — nothing to resume/, err)
    end
  end

  def test_the_dry_run_lists_the_projection_stages
    with_library do |config|
      out, _err, status = with_config(config) { run_cli(%w[rebuild --dry-run]) }
      assert_nil status
      assert_match(/^\s+silver lemmas grc\s+unpriced$/, out, "a stage of its own in the priced plan")
      assert_match(/silver lemmas: the run ends by projecting the local-lemmas shelf — grc/, out)
      refute File.exist?(config.catalog_path)
    end
  end

  def test_the_dry_run_prices_a_never_rebuilt_lane_from_its_standalone_projection
    with_library do |config|
      ledger = Nabu::Store::Ledger.open!(config.history_path)
      Nabu::Ops::SilverLemmaStages.record_standalone!(ledger, language: "grc", seconds: 720, rows: 1)
      ledger.disconnect
      out, = with_config(config) { run_cli(%w[rebuild --dry-run]) }
      assert_match(/^\s+silver lemmas grc\s+~12m \(lemma-enrich --index-only \d{4}-\d\d-\d\d\)$/, out)
      assert_match(/1 priced from a lemma-enrich --index-only run \(an estimate\)/, out)
    end
  end

  def test_an_absent_shelf_dry_run_says_so_in_one_line
    with_library(shelf: false) do |config|
      out, = with_config(config) { run_cli(%w[rebuild --dry-run]) }
      assert_equal 1, out.scan("nothing to project").size
      refute_match(/silver lemmas grc/, out)
    end
  end

  # -- the incremental rebuild --------------------------------------------------

  def test_an_incremental_run_keeps_a_lane_it_dropped_nothing_of
    with_library do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      out, err, status = with_config(config) { run_cli(%w[rebuild --incremental]) }
      assert_nil status, err
      assert_match(/silver lemmas grc: kept — the run dropped none of its rows/, out)
      assert_equal 2, silver_rows(config)
      assert_empty ledger_rows(config, kind: "incremental", stage: "silver_lemmas_grc")
    end
  end

  # A replayed source's slice refresh deletes its silver rows and
  # re-applies none: the run projects that lane again.
  def test_an_incremental_run_projects_again_a_lane_a_replay_dropped
    with_library do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      File.write(File.join(config.canonical_dir, "corpus", "two.txt"), "Odyssey\nἄνδρα\nμοι\n")
      out, err, status = with_config(config) { run_cli(%w[rebuild --incremental]) }
      assert_nil status, err
      assert_match(/silver lemmas grc: projected again — a replayed source carries grc passages/, out)
      assert_match(/indexed 1 passages \(1 silver rows\) — skipped: 1 already covered/, out,
                   "the replayed source's row was gone and is projected again; the other source's stood")
      assert_equal 2, silver_rows(config), "the replay's dropped silver row is back"
      found, = with_config(config) { run_cli(%w[search --lemma μῆνις --lang grc]) }
      assert_match(/#{Regexp.escape(PASSAGE)} \[grc\] \[silver\]/, found)
      assert_equal 1, ledger_rows(config, kind: "incremental", stage: "silver_lemmas_grc").size
    end
  end

  def test_the_incremental_dry_run_names_the_shelf
    with_library do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      out, = with_config(config) { run_cli(%w[rebuild --incremental --dry-run]) }
      assert_match(/silver lemmas: grc — a lane is projected again at the end only where the run drops its rows/,
                   out)
    end
  end

  # -- the standalone command ---------------------------------------------------

  # The command names its lanes (lat, syc, xct); a Latin record on the
  # rig's Greek passage is skipped as language-drifted, and the pass is
  # still timed.
  def test_a_standalone_index_only_run_records_its_time
    with_library(shelf: false) do |config|
      with_config(config) { run_cli(%w[rebuild]) }
      Nabu::LemmaShelf.new(dir: Nabu::LemmaShelf.dir(config)).append_batch!(
        language: "lat", records: [Nabu::LemmaShelf::Record.new(
          urn: PASSAGE, language: "lat", source: "corpus", model: "stanza", model_version: "1.14.0",
          package: "la:ittb", tokens: [%w[ira ira NOUN]], generated_at: "2026-12-30T00:00:00Z"
        )]
      )
      _out, err, status = with_config(config) { run_cli(%w[lemma-enrich lat --index-only]) }
      assert_nil status, err
      rows = ledger_rows(config, kind: "lemma", stage: "index_only")
      assert_equal 1, rows.size
      assert_equal "lat", rows.first[:scope]
    end
  end
end
