# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# A TestAdapter whose fetch succeeds with no network: the canonical dir
# already holds the corpus, fetch only reports a pinned sha.
class CiteFetchAdapter < TestAdapter
  def fetch(_workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    Nabu::FetchReport.new(sha: "deadbeefcafe0123", fetched_at: Time.utc(2026, 12, 10, 22, 15))
  end
end

# `nabu cite`, `nabu changelog`, the upstream line of `nabu show` and the
# library state a sync and a rebuild record — end to end through the CLI
# on a synced throwaway corpus.
class CiteCommandTest < Minitest::Test
  PASSAGE = "urn:nabu:test_adapter:one:1"
  DOCUMENT = "urn:nabu:test_adapter:one"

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

  def with_env
    Dir.mktmpdir("nabu-cite") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      File.write(File.join(corpus, "two.txt"), "Odyssey\nἄνδρα\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: CiteFetchAdapter\n  wired: true\n  sync_policy: manual\n")
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources, config_path: File.join(root, "config", "nabu.yml")
      )
      with_config(config) { yield config }
    end
  end

  def synced
    with_env do |config|
      _out, err, status = run_cli(%w[sync corpus])
      assert_nil status, err
      yield config
    end
  end

  def ledger(config)
    db = Nabu::Store.connect(config.history_path)
    yield db
  ensure
    db&.disconnect
  end

  def test_a_sync_records_the_state_and_dates_the_pin
    synced do |config|
      ledger(config) do |db|
        assert_equal 1, db[:library_states].count
        assert_equal "sync corpus", db[:library_states].first[:trigger]
        assert_equal "2026-12-10T22:15:00Z", db[:pins].first[:fetched_at]
      end
    end
  end

  def test_cite_prints_the_text_citation
    synced do |config|
      out, err, status = run_cli(["cite", PASSAGE])
      assert_nil status, err
      state = ledger(config) { |db| db[:library_states].first[:state_id] }
      today = Time.now.utc.to_date.iso8601
      assert_equal <<~TEXT, out
        Iliad. #{PASSAGE} (passage, revision 1).
        Conformance Test Adapter (corpus), https://example.invalid/test_adapter — upstream pin deadbeefcafe, retrieved 2026-12-10.
        Licence: CC0 1.0 (hand-written test data) [open]
        Content sha256: #{passage_sha(config)}
        Cited from Nabu #{Nabu::VERSION}, library state #{state} (#{today}).
      TEXT
    end
  end

  def test_cite_formats_bibtex_and_csl_json
    synced do
      bib, = run_cli(["cite", DOCUMENT, "--format", "bibtex"])
      assert_match(/\A@misc\{nabu:test_adapter:one,\n/, bib)
      assert_includes bib, "  urldate = {2026-12-10},"

      json, = run_cli(["cite", PASSAGE, "--format", "csl-json"])
      item = JSON.parse(json).fetch(0)
      assert_equal PASSAGE, item["id"]
      assert_equal "deadbeefcafe0123", item["version"]
      assert_equal({ "date-parts" => [[2026, 12, 10]] }, item["accessed"])
    end
  end

  def test_cite_refuses_an_unknown_urn_and_format
    synced do
      _out, err, status = run_cli(%w[cite urn:nabu:nothing])
      assert_equal 1, status
      assert_match(/urn not found: urn:nabu:nothing/, err)

      _out, err, status = run_cli(["cite", PASSAGE, "--format", "ris"])
      assert_equal 1, status
      assert_match(/--format must be one of text, bibtex, csl-json/, err)
    end
  end

  def test_show_prints_the_upstream_pin_and_retrieval_date
    synced do
      out, err, status = run_cli(["show", PASSAGE])
      assert_nil status, err
      assert_match(/^  upstream: pin deadbeefcafe, retrieved 2026-12-10$/, out)

      out, = run_cli(["show", DOCUMENT])
      assert_match(/^  upstream: pin deadbeefcafe, retrieved 2026-12-10$/, out)
    end
  end

  def test_changelog_lists_each_sync_with_its_counts
    synced do
      File.write(File.join(Nabu::Config.load.canonical_dir, "corpus", "three.txt"), "Hymns\nἄνδρα\n")
      run_cli(%w[sync corpus --parse-only])
      out, err, status = run_cli(%w[changelog corpus])
      assert_nil status, err
      today = Date.today.iso8601
      lines = out.lines.map(&:rstrip)
      assert_equal "corpus — 2 recorded syncs (newest first; dates only)", lines[0]
      assert_equal "  #{today}  +1 added  ~0 revised  -0 withdrawn", lines[1]
      assert_equal "    no findings recorded", lines[2], "the newest sync's findings stand under it"
      assert_equal "  #{today}  +2 added  ~0 revised  -0 withdrawn", lines[3]
    end
  end

  # -- a sync keeps its findings (ledger run_findings) -----------------------

  def record_findings(config, run_id, *triples, cap: Nabu::Store::RunFindings::CAP)
    collector = Nabu::Store::RunFindings::Collector.new(cap: cap)
    triples.each { |kind, subject, detail| collector.add(kind, subject, detail) }
    ledger(config) { |db| Nabu::Store::RunFindings.record!(db, run_id: run_id, findings: collector.list) }
  end

  def test_changelog_prints_the_newest_syncs_findings_failures_first
    synced do |config|
      run_id = ledger(config) { |db| db[:runs].max(:id) }
      record_findings(config, run_id,
                      ["withdrawn", "urn:x:gone", "upstream-gone"],
                      ["quarantined", "urn:x:a", "malformed XML at line 532"],
                      ["quarantined", "urn:x:b", "no edition division"],
                      ["quarantined", "urn:x:c", "citation depth"], cap: 2)
      out, err, status = run_cli(%w[changelog corpus])
      assert_nil status, err
      lines = out.lines.map(&:rstrip)
      assert_equal ["    quarantined 3:", "      urn:x:a — malformed XML at line 532",
                    "      urn:x:b — no edition division", "      … and 1 more",
                    "    withdrawn 1:", "      urn:x:gone — upstream-gone"], lines[2..7]
    end
  end

  def test_changelog_last_and_run_select_the_findings_shown
    synced do |config|
      File.write(File.join(Nabu::Config.load.canonical_dir, "corpus", "three.txt"), "Hymns\nἄνδρα\n")
      run_cli(%w[sync corpus --parse-only])
      first, second = ledger(config) { |db| db[:runs].order(:id).select_map(:id) }
      record_findings(config, first, ["quarantined", "urn:x:old", "bad"])

      out, = run_cli(%w[changelog corpus])
      refute_includes out, "urn:x:old", "by default only the newest sync's findings"
      out, = run_cli(%w[changelog corpus --last 2])
      assert_includes out, "urn:x:old — bad"

      out, err, status = run_cli(["changelog", "--run", first.to_s])
      assert_nil status, err
      assert_equal "corpus — sync #{first} (succeeded; dates only)", out.lines.first.rstrip
      assert_includes out, "urn:x:old — bad"

      _out, err, status = run_cli(["changelog", "elsewhere", "--run", second.to_s])
      assert_equal 1, status
      assert_match(/sync #{second} is of corpus, not elsewhere/, err)
    end
  end

  # A rebuild's replay of the source stands in the list as what it is —
  # not a change, a re-reading — with what it set aside under it.
  def replay_row(config, at:, errored:)
    ledger(config) do |db|
      db[:runs].insert(source_slug: "corpus", kind: "rebuild", status: "succeeded", started_at: at,
                       loaded_at: at + 60, finished_at: at + 120, added: 2, updated: 0, withdrawn_count: 0,
                       errored: errored)
    end
  end

  def test_changelog_lists_a_rebuild_replay_with_what_it_set_aside
    synced do |config|
      id = replay_row(config, at: Time.now + 3600, errored: 1)
      record_findings(config, id, ["quarantined", "urn:x:a", "malformed XML at line 532"])
      out, err, status = run_cli(%w[changelog corpus])
      assert_nil status, err
      lines = out.lines.map(&:rstrip)
      assert_equal "corpus — 1 recorded sync, 1 rebuild replay (newest first; dates only)", lines[0]
      assert_match(/\A  \d{4}-\d\d-\d\d  rebuild replay: 2 re-read, 1 quarantined\z/, lines[1])
      assert_equal ["    quarantined 1:", "      urn:x:a — malformed XML at line 532"], lines[2..3]
      assert_match(/\A  \d{4}-\d\d-\d\d  \+2 added  ~0 revised  -0 withdrawn\z/, lines[4])

      out, = run_cli(["changelog", "--run", id.to_s])
      assert_equal "corpus — rebuild replay #{id} (succeeded; dates only)", out.lines.first.rstrip
      assert_includes out, "urn:x:a — malformed XML at line 532"
    end
  end

  # A replay recorded before replays kept their findings says how many it
  # set aside and that their names were not kept — never "no findings".
  def test_changelog_says_when_a_replay_kept_no_names
    synced do |config|
      replay_row(config, at: Time.now + 3600, errored: 27)
      out, = run_cli(%w[changelog corpus])
      lines = out.lines.map(&:rstrip)
      assert_equal "    27 quarantined; this run did not record their names", lines[2]
    end
  end

  def test_changelog_names_a_newest_attempt_that_failed
    synced do |config|
      ledger(config) do |db|
        db[:runs].insert(source_slug: "corpus", kind: "sync", status: "failed", started_at: Time.now,
                         finished_at: Time.now, notes: "HTTP 503 for https://example.invalid/x (3 tries)")
      end
      out, = run_cli(%w[changelog corpus])
      assert_match(/^  latest attempt: \d{4}-\d\d-\d\d  FAILED — HTTP 503 for .* \(3 tries\)$/, out)
    end
  end

  # A failed run records no findings: instead of "no findings recorded"
  # it names the failure's class (read from the log of the run card that
  # ran it) and where that log is.
  def test_changelog_names_a_failed_runs_class_and_its_log
    synced do |config|
      now = Time.now
      id = ledger(config) do |db|
        db[:runs].insert(source_slug: "corpus", kind: "sync", status: "failed", started_at: now,
                         finished_at: now + 9, notes: "256 out of char range")
      end
      log = failed_load_card(config, at: now - 1)
      out, err, status = run_cli(["changelog", "--run", id.to_s])
      assert_nil status, err
      lines = out.lines.map(&:rstrip)
      assert_match(/FAILED — 256 out of char range\z/, lines[1])
      assert_equal "    failed with RangeError — its log: #{log}", lines[2]
      refute_includes out, "no findings recorded"
    end
  end

  # A failed run no run card covers (a sync typed at a terminal) says so.
  def test_changelog_says_where_a_failed_run_without_a_card_printed_its_error
    synced do |config|
      id = ledger(config) do |db|
        db[:runs].insert(source_slug: "corpus", kind: "sync", status: "failed", started_at: Time.now,
                         finished_at: Time.now, notes: "boom")
      end
      out, = run_cli(["changelog", "--run", id.to_s])
      assert_includes out.lines.map(&:rstrip),
                      "    failed — no run log covers this run, so its class is not on record " \
                      "(a sync typed at a terminal printed its error there)"
      refute_includes out, "no findings recorded"
    end
  end

  def failed_load_card(config, at:)
    dir = Nabu::Ops::RunCards.dir(config.local_dir)
    FileUtils.mkdir_p(dir)
    clock = at
    cards = Nabu::Ops::RunCards.new(dir: dir, now: -> { clock.utc }, alive: ->(_) { false })
    log = File.join(dir, "load-corpus.log")
    id = cards.start!(kind: "load", scope: "corpus", pid: 4242, started_by: "owner", log: log)
    File.write(log, <<~LOG)
      2026-12-26T14:02:34Z STEP sync --parse-only: sync corpus --parse-only --accept-long
        /x/lib/nabu/adapters/corpus.rb:307:in 'Integer#chr': 256 out of char range (RangeError)
        \tfrom /x/lib/nabu/sync_runner.rb:442:in 'Nabu::SyncRunner#sync_entry'
      2026-12-26T14:02:44Z END load corpus failed at sync --parse-only (exit 1)
    LOG
    clock = at + 12
    cards.finish!(id, state: "finished", exit_status: 1, result: "load corpus failed")
    log
  end

  def test_changelog_batch_lists_the_newest_sync_all_failures_first
    synced do |config|
      now = Time.now
      ok_id = failed_id = nil
      ledger(config) do |db|
        db[:runs].insert(source_slug: "older", kind: "sync", status: "succeeded", pid: 11, started_at: now - 7200,
                         finished_at: now - 7100, added: 0, updated: 0, withdrawn_count: 0, errored: 0)
        ok_id = db[:runs].insert(source_slug: "alpha", kind: "sync", status: "succeeded", pid: 42,
                                 started_at: now - 60, finished_at: now - 50, added: 3, updated: 1,
                                 withdrawn_count: 0, errored: 0)
        failed_id = db[:runs].insert(source_slug: "beta", kind: "sync", status: "failed", pid: 42,
                                     started_at: now - 40, finished_at: now - 39, notes: "HTTP 503 (3 tries)")
      end
      record_findings(config, ok_id, ["withdrawn", "urn:x:w", "upstream-gone"])
      out, err, status = run_cli(%w[changelog --batch])
      assert_nil status, err
      lines = out.lines.map(&:rstrip)
      assert_match(/\Async batch of \d{4}-\d\d-\d\d — 2 source\(s\), 1 not succeeded/, lines[0])
      assert_match(/\A  beta  \d{4}-\d\d-\d\d  FAILED — HTTP 503 \(3 tries\)\z/, lines[1])
      assert_match(/\A    failed — no run log covers this run/, lines[2], "a failed run names no empty findings")
      assert_match(/\A  alpha  .*\+3 added  ~1 revised  -0 withdrawn\z/, lines[3])
      assert_equal ["    withdrawn 1:", "      urn:x:w — upstream-gone"], lines[4..5]
      refute_includes out, "older", "another process's syncs are another batch"
      assert_equal "beta", ledger(config) { |db| db[:runs].where(id: failed_id).get(:source_slug) }
    end
  end

  def test_changelog_without_a_source_or_batch_says_what_it_takes
    with_env do
      _out, err, status = run_cli(%w[changelog])
      assert_equal 1, status
      assert_match(/name a SOURCE, or pass --batch or --run ID/, err)
    end
  end

  def test_changelog_of_a_source_with_no_syncs_says_so
    with_env do
      _out, err, status = run_cli(%w[changelog nowhere])
      assert_equal 1, status
      assert_match(/no recorded syncs for nowhere/, err)
    end
  end

  def test_a_rebuild_records_the_state
    with_env do |config|
      _out, err, status = run_cli(%w[rebuild])
      assert_nil status, err
      ledger(config) do |db|
        assert_equal ["rebuild"], db[:library_states].select_map(:trigger)
      end
    end
  end

  private

  def passage_sha(config)
    db = Nabu::Store.connect(config.catalog_path)
    db[:passages].where(urn: PASSAGE).get(:content_sha256)
  ensure
    db&.disconnect
  end
end
