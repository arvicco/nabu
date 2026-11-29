# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The overlap table's residue: `index refresh`, `index maintain`, `embed`
# and `lemma-enrich` ask Ops::RunAdmission at start over the live run
# cards (kinds index / maintain / embed / lemma) and refuse with the
# table's one line, exit 1, before anything opens for writing. A live
# rebuild refuses all four; a same-class run refuses its own kind (one
# index writer at a time; one run per side store).
class CLILongCommandAdmissionTest < Minitest::Test
  def test_every_long_command_refuses_beside_a_live_rebuild
    with_env do |config, cards|
      card = cards.start!(kind: "rebuild", scope: "corpus", pid: Process.pid, started_by: "owner")
      {
        %w[index refresh corpus] => "index refresh refused — a rebuild is running (pid #{Process.pid}, " \
                                    "run card #{card}) — index is an index writer, which may not start " \
                                    "beside a rebuild",
        %w[index maintain] => "index maintain refused — a rebuild is running (pid #{Process.pid}, run card " \
                              "#{card}) — maintain is an index writer, which may not start beside a rebuild",
        %w[embed] => "embed refused — a rebuild is running (pid #{Process.pid}, run card #{card}) — embed is " \
                     "a side-store writer, which may not start beside a rebuild",
        %w[lemma-enrich lat] => "lemma-enrich refused — a rebuild is running (pid #{Process.pid}, run card " \
                                "#{card}) — lemma is a side-store writer, which may not start beside a rebuild"
      }.each do |argv, line|
        _out, err, status = with_config(config) { run_cli(argv) }
        assert_equal 1, status, argv.join(" ")
        assert_equal "#{line}\n", err, argv.join(" ")
      end
      assert_equal [card], cards.all.map(&:id), "a refusal writes no card"
    end
  end

  def test_one_index_writer_at_a_time
    with_env do |config, cards|
      cards.start!(kind: "maintain", scope: "corpus", pid: Process.pid, started_by: "owner")
      _out, err, status = with_config(config) { run_cli(%w[index refresh corpus]) }
      assert_equal 1, status
      assert_match(/\Aindex refresh refused — a maintain of corpus is running .* — /, err)
      assert_match(/— index is an index writer, which may not start beside an index writer$/, err)
    end
  end

  def test_one_run_per_side_store
    with_env do |config, cards|
      cards.start!(kind: "embed", scope: "corpus", pid: Process.pid, started_by: "owner")
      _out, err, status = with_config(config) { run_cli(%w[embed]) }
      assert_equal 1, status
      assert_match(/\Aembed refused — an embed of corpus is running .* — one run per vectors store$/, err)

      cards.start!(kind: "lemma", scope: "lat", pid: Process.pid, started_by: "owner")
      _out, err, status = with_config(config) { run_cli(%w[lemma-enrich lat]) }
      assert_equal 1, status
      assert_match(/— one run per lemma shelf store$/, err)
    end
  end

  # A live crawl, a died rebuild and a queued load refuse nothing: the
  # commands proceed past the table (here into their own next check).
  def test_crawls_died_runs_and_queued_cards_never_refuse
    with_env do |config, cards|
      cards.start!(kind: "crawl", scope: "corpus", pid: Process.pid, started_by: "owner")
      cards.start!(kind: "rebuild", scope: "corpus", pid: dead_pid, started_by: "owner")
      cards.queue!(kind: "load", scope: "corpus", queued_by: "crawl")
      FileUtils.rm_f(config.fulltext_path)
      out, err, status = with_config(config) { run_cli(%w[index maintain]) }
      assert_nil status, err
      assert_match(/index maintain: no fulltext index/, out)
    end
  end

  private

  def with_env
    Dir.mktmpdir("nabu-long-admission") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  embed_index: true\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      # The table is asked before any store opens: placeholder files pass
      # the commands' own "no catalog / no index" checks.
      FileUtils.mkdir_p(config.db_dir)
      File.write(config.catalog_path, "")
      File.write(config.fulltext_path, "")
      yield config, Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir))
    end
  end

  def dead_pid
    pid = Process.spawn(RbConfig.ruby, "-e", "exit 0")
    Process.wait(pid)
    pid
  end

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
end
