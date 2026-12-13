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
      assert_equal "  #{today}  +2 added  ~0 revised  -0 withdrawn", lines[2]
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
