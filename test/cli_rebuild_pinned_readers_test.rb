# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu rebuild` when the library's own reader servers pin the files it
# drops: the refusal names them and the command that frees the disk; on
# --stop-readers (or a "y" at a terminal) the rebuild stops them, reads
# its preflight again and runs. The disk, the holders, the process table,
# the signal and the process probe are all faked: no real process is
# touched and no real disk is read.
class CLIRebuildPinnedReadersTest < Minitest::Test
  READERS = "4683 ruby bin/nabu mcp\n"

  def setup
    @signals = []
    @stopped = false
  end

  def test_without_the_flag_and_no_terminal_the_refusal_names_the_readers_and_the_command
    with_pinned_library do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_equal 1, status
      assert_match(/pinned by pid 4683 \(`nabu mcp`, holds .*\); with them stopped .* is available at the drop: /,
                   out + err)
      assert_match(/run `nabu rebuild --stop-readers`/, out + err)
      assert_empty @signals, "nothing is stopped without the flag or a yes"
    end
  end

  def test_the_flag_stops_the_readers_reads_the_preflight_again_and_rebuilds
    with_pinned_library do |config|
      out, err, status = with_config(config) { run_cli(%w[rebuild --stop-readers]) }

      assert_nil status, "the rebuild ran:\n#{err}"
      assert_equal [["TERM", 4683]], @signals
      assert_match(/stopped pid 4683 — restart it after the rebuild/, out)
      assert_match(/verdict: CLEAR/, out)
    end
  end

  def test_a_yes_at_the_terminal_stops_them_too
    asked = []
    ask = lambda do |question|
      asked << question
      true
    end
    with_pinned_library(ask: ask) do |config|
      _out, err, status = with_config(config) { run_cli(%w[rebuild]) }

      assert_nil status, "the rebuild ran:\n#{err}"
      assert_match(/pid 4683 \(`nabu mcp`/, asked.first)
      assert_equal [["TERM", 4683]], @signals
    end
  end

  def test_the_dry_run_names_the_remedy_and_stops_nothing
    with_pinned_library do |config|
      out, = with_config(config) { run_cli(%w[rebuild --dry-run --stop-readers]) }

      assert_match(/verdict: BLOCKED — disk: .*run `nabu rebuild --stop-readers`/, out)
      assert_empty @signals
    end
  end

  private

  # A library with a catalog (one parse-only sync), a disk with no free
  # space, and a `nabu mcp` reader holding the catalog until it is
  # signalled.
  def with_pinned_library(ask: ->(_question) { false })
    with_sync_env do |config|
      _out, err, status = with_config(config) { run_cli(%w[sync corpus --parse-only]) }
      assert_nil status, err
      holders = lambda do |paths|
        @stopped ? [] : [[4683, "ruby", paths.find { |path| path == config.catalog_path }]]
      end
      with_seams(preflight: { ps_output: -> { READERS }, holders: holders, free_bytes: ->(_dir) { 0 } },
                 stop: { ask: ask, kill: method(:fake_kill), alive: ->(_pid) { !@stopped },
                         sleeper: ->(_seconds) {} }) do
        yield config
      end
    end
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
