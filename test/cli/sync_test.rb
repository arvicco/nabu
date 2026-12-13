# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# A fetch that fails as an unreachable or refusing upstream does.
class SyncExitFetchErrorAdapter < TestAdapter
  def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    raise Nabu::FetchError, "#{File.basename(workdir)} fetch failed into #{workdir}: HTTP 403 for https://example.invalid/f"
  end
end

# A fetch that dies on the file system (a read-only held file it cannot
# replace): the system-call error a file copy raises.
class SyncExitEaccesAdapter < TestAdapter
  def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    raise Errno::EACCES, File.join(workdir, "held.txt")
  end
end

# A fetch that succeeds with nothing on the network.
class SyncExitFetchOkAdapter < TestAdapter
  def fetch(_workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
    Nabu::FetchReport.new(sha: "deadbeefcafe", fetched_at: Time.now)
  end
end

# The exit status of `nabu sync` when a fetch fails: a failed fetch is a
# failed sync, on every path (one slug, several slugs, --fetch-only,
# --all), exactly as a failed load is — and a file-system error inside a
# fetch is the same one-line "fetch failed" report, never a backtrace.
class SyncExitStatusTest < Minitest::Test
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

  # +sources+: slug => [adapter class name, wired, sync_policy].
  def with_env(sources)
    Dir.mktmpdir("nabu-sync-exit") do |root|
      yaml = +""
      sources.each do |slug, (klass, wired, policy)|
        dir = File.join(root, "canonical", slug)
        FileUtils.mkdir_p(dir)
        File.write(File.join(dir, "#{slug}-one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
        yaml << "#{slug}:\n  adapter: #{klass}\n  wired: #{wired}\n  sync_policy: #{policy}\n"
      end
      path = File.join(root, "sources.yml")
      File.write(path, yaml)
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: path, config_path: File.join(root, "config", "nabu.yml"))
      with_config(config) { yield config }
    end
  end

  def test_an_unwired_source_whose_fetch_fails_exits_non_zero
    with_env("bad" => ["SyncExitFetchErrorAdapter", false, "manual"]) do
      _out, err, status = run_cli(%w[sync bad])
      assert_equal 1, status, "a failed fetch is a failed sync, verification sync included"
      assert_match(/bad fetch failed into .*HTTP 403/, err)
    end
  end

  def test_a_list_with_a_failed_fetch_exits_non_zero
    with_env("bad" => ["SyncExitFetchErrorAdapter", false, "manual"],
             "good" => ["SyncExitFetchOkAdapter", true, "manual"]) do
      _out, err, status = run_cli(%w[sync good bad])
      assert_equal 1, status
      assert_match(/failed 1 \(bad\)/, err)
    end
  end

  def test_a_fetch_only_sync_whose_fetch_fails_exits_non_zero
    with_env("bad" => ["SyncExitFetchErrorAdapter", false, "manual"]) do
      _out, err, status = run_cli(%w[sync bad --fetch-only])
      assert_equal 1, status
      assert_match(/bad fetch failed/, err)
    end
  end

  def test_sync_all_with_a_failed_fetch_exits_non_zero_after_the_batch
    with_env("bad" => ["SyncExitFetchErrorAdapter", true, "auto"],
             "good" => ["SyncExitFetchOkAdapter", true, "auto"]) do
      out, err, status = run_cli(%w[sync --all])
      assert_equal 1, status, "one failed member makes the batch exit non-zero"
      assert_match(/bad\s+FAILED — bad fetch failed/, out)
      assert_match(/good\s+deadbeefcafe/, out, "the rest of the batch still runs")
      assert_match(/sync --all: 1 of 2 failed — bad/, err)
    end
  end

  def test_sync_all_with_nothing_failed_exits_zero
    with_env("good" => ["SyncExitFetchOkAdapter", true, "auto"]) do
      _out, _err, status = run_cli(%w[sync --all])
      assert_nil status
    end
  end

  def test_a_file_system_error_inside_a_fetch_is_the_one_line_fetch_failed_report
    with_env("held" => ["SyncExitEaccesAdapter", false, "manual"]) do
      _out, err, status = run_cli(%w[sync held])
      assert_equal 1, status
      assert_match(%r{held fetch failed into \S+/canonical/held: Permission denied - \S+/held\.txt}, err)
      refute_match(/\.rb:\d+:in /, err, "no backtrace")
    end
  end

  def test_a_file_system_error_inside_a_fetch_only_sync_is_reported_the_same_way
    with_env("held" => ["SyncExitEaccesAdapter", false, "manual"]) do
      _out, err, status = run_cli(%w[sync held --fetch-only])
      assert_equal 1, status
      assert_match(/held fetch failed into .*Permission denied/, err)
    end
  end
end
