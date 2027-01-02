# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu rebuild` when the library's own reader servers pin the files it
# drops: by default the rebuild reads each one's command line, working
# directory and port, stops them, reads its preflight again, runs — and
# starts the servers again as its last act, completed or not (a stdio
# `nabu mcp` comes back at its client's next call and is only named).
# --keep-readers refuses instead, naming them. The disk, the holders, the
# process table, the signal, the probes and the spawn are all faked: no
# real process is touched and no real disk is read.
class CLIRebuildPinnedReadersTest < Minitest::Test
  READERS = "4683 ruby bin/nabu mcp\n23722 ruby bin/nabu server\n"

  def setup
    @signals = []
    @stopped = false
    @spawned = []
  end

  def test_keep_readers_refuses_and_names_the_readers
    with_pinned_library do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild --keep-readers]) }

      assert_equal 1, status
      assert_match(/pinned by pid 4683 \(`nabu mcp`, holds .*\); with them stopped .* is available at the drop: /,
                   out + err)
      assert_match(/a plain `nabu rebuild` stops them itself .*--keep-readers refuses instead/, out + err)
      assert_empty @signals, "nothing is stopped under --keep-readers"
      assert_empty @spawned
    end
  end

  def test_by_default_the_readers_are_stopped_the_run_rebuilds_and_the_server_comes_back
    with_pinned_library do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_nil status, "the rebuild ran:\n#{err}"
      assert_equal [["TERM", 4683], ["TERM", 23_722]], @signals
      assert_match(/stopped pid 23722 — the rebuild starts it again at its end/, out)
      assert_match(/verdict: CLEAR/, out)
      assert_equal 1, @spawned.size, "only the server is started again"
      argv, cwd = @spawned.first
      assert_equal %w[ruby bin/nabu server --port 8791 --no-browser], argv
      assert_equal "/srv/library", cwd
      assert_match(%r{restarted `bin/nabu server` \(was pid 23722, now pid 9999\) — http://127\.0\.0\.1:8791/}, out)
      assert_match(/pid 4683 \(`nabu mcp`, started by its client\) — not restarted: it comes back at the client's next/,
                   out)
      log = File.read(out[/rebuild log → (\S+)/, 1])
      assert_operator log.rindex("rebuild COMPLETED"), :<, log.rindex("restarted `bin/nabu server`"),
                      "the restart is the run's last act"
    end
  end

  def test_a_failed_run_starts_the_server_again_and_says_what_it_serves
    original = Nabu::Store::Indexer.method(:rebuild!)
    with_pinned_library do |config|
      Nabu::Store::Indexer.define_singleton_method(:rebuild!) { |*, **| raise Nabu::Error, "index boom" }
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_equal 1, status
      assert_match(/index boom/, err, "one line, no backtrace")

      assert_match(/the readers started again serve a partial catalogue and index as the run left it /, out)
      assert_match(/\(it stopped in fulltext_index\)/, out)
      assert_equal 1, @spawned.size
    end
  ensure
    Nabu::Store::Indexer.define_singleton_method(:rebuild!, original)
  end

  def test_a_server_that_cannot_be_started_is_one_line_and_never_fails_the_rebuild
    spawn = ->(_argv, _cwd, _log) { raise Errno::ENOENT, "ruby" }
    with_pinned_library(spawn: spawn) do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_nil status, err
      assert_match(/could not restart pid 23722 .*No such file or directory.* — start it by hand/, out)
    end
  end

  def test_the_dry_run_names_the_remedy_and_stops_nothing
    with_pinned_library do |config|
      out, = with_config(config) { run_cli(%w[rebuild --dry-run]) }

      assert_match(/verdict: BLOCKED — disk: .*a plain `nabu rebuild` stops them itself/, out)
      assert_empty @signals
    end
  end

  private

  # A library with a catalog (one parse-only sync), a disk with no free
  # space, and a `nabu mcp` reader holding the catalog until it is
  # signalled.
  def with_pinned_library(spawn: nil)
    with_sync_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync corpus --parse-only]) }
      assert_nil status, err
      holders = lambda do |paths|
        catalog = paths.find { |path| path == config.catalog_path }
        @stopped ? [] : [[4683, "ruby", catalog], [23_722, "ruby", catalog]]
      end
      with_seams(preflight: { ps_output: -> { READERS }, holders: holders, free_bytes: ->(_dir) { 0 } },
                 stop: { kill: method(:fake_kill), alive: ->(_pid) { !@stopped }, sleeper: ->(_seconds) {},
                         args: ->(pid) { READERS.lines.find { |line| line.start_with?("#{pid} ") }.split(" ", 2).last },
                         cwd: ->(_pid) { "/srv/library" }, port: ->(pid) { pid == 23_722 ? 8791 : nil },
                         spawn: spawn || method(:fake_spawn) }) do
        yield config
      end
    end
  end

  def fake_spawn(argv, cwd, _log)
    @spawned << [argv, cwd]
    9999
  end

  def fake_kill(signal, pid)
    @signals << [signal, pid]
    @stopped = true
  end

  def with_seams(preflight:, stop:)
    original = [Nabu::CLI.rebuild_preflight_seams, Nabu::CLI.reader_stop_seams]
    Nabu::CLI.rebuild_preflight_seams = original[0].merge(preflight)
    Nabu::CLI.reader_stop_seams = stop
    yield
  ensure
    Nabu::CLI.rebuild_preflight_seams, Nabu::CLI.reader_stop_seams = original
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

  # One TestAdapter source "corpus" (two documents) with canonical data.
  def with_sync_env
    Dir.mktmpdir("nabu-cli-pinned") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      File.write(File.join(corpus, "two.txt"), "Odyssey\nἄνδρα\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n")
      yield Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: sources, config_path: File.join(root, "config", "nabu.yml")
      )
    end
  end
end
