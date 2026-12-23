# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "yaml"

# `nabu requests` — the run requests' register in the terminal, one card in
# full, the render, the one migration, the loop's withdraw and gate, and
# the write-through of the register's path (Nabu::RequestsCLI). Every case
# runs against a throwaway instance.
class RequestsCommandTest < Minitest::Test
  A = Nabu::Ops::RunApprovals
  PUBLIC = Nabu::TestSupport.fixtures("run_requests")

  def setup
    @root = Dir.mktmpdir("nabu-requests-cli")
    @config = Nabu::Config.new(canonical_dir: File.join(@root, "canonical"), db_dir: File.join(@root, "db"),
                               local_dir: File.join(@root, "local"),
                               sources_path: File.join(@root, "config", "sources.yml"),
                               config_path: File.join(@root, "config", "nabu.yml"))
    @register = File.join(@root, "run-requests.md")
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def gateway = A.new(dir: A.dir(@config.local_dir), register: :settings)

  def settings = Nabu::Config.local_settings_path(@config.local_dir)

  def test_requests_prints_the_register_body_and_show_prints_one_card_in_full
    RunRequestSeed.ask!(gateway, kind: "load", scope: "skvr", what: "First load of the songs: 89,247 texts.")
    out, err, status = run_cli(%w[requests])
    assert_nil status, err
    assert_match(%r{\ARun requests\n\nRendered by `bin/nabu requests render`}, out)
    assert_match(/^Asked \(1\)$/, out)
    assert_match(/^skvr — first load of the songs$/, out)
    assert_match(%r{^- \*\*Answer:\*\* `bin/nabu yes skvr` · `bin/nabu no skvr`$}, out)
    refute_match(/^#/, out)

    out, = run_cli(%w[requests --json])
    card = JSON.parse(out).first
    assert_equal %w[skvr asked load], card.values_at("name", "state", "kind")

    out, err, status = run_cli(%w[requests show skvr])
    assert_nil status, err
    assert_equal YAML.safe_load(out), YAML.safe_load_file(gateway.find("skvr").path)
    _out, err, status = run_cli(%w[requests show nothing])
    assert_equal 1, status
    assert_match(/requests show: no request named "nothing"/, err)
  end

  def test_board_sets_the_one_key_and_render_writes_the_register_there
    FileUtils.mkdir_p(File.dirname(settings))
    File.write(settings, "email:\n  download_token: \"fixture-token\"\n")
    out, err, status = run_cli(["requests", "board", @register])
    assert_nil status, err
    assert_equal "set boards.run_requests in the settings overlay; every other line kept\n", out
    refute_includes out, "fixture-token"
    assert_equal "email:\n  download_token: \"fixture-token\"\nboards:\n  run_requests: \"#{@register}\"\n",
                 File.read(settings)

    RunRequestSeed.ask!(gateway, kind: "load", scope: "skvr")
    assert File.file?(@register), "the filing rendered it"
    FileUtils.rm(@register)
    out, = run_cli(%w[requests render])
    assert_equal "register rendered: #{@register} (1 asked · 0 answered · 0 running · 0 ended)\n", out
    assert_equal Nabu::Ops::RunRequests.terminal(File.read(@register)).lines.drop(3),
                 run_cli(%w[requests]).first.lines.drop(3), "the terminal prints the file's own text"
  end

  def test_render_without_the_key_says_so
    out, err, status = run_cli(%w[requests render])
    assert_nil status, err
    assert_equal "register not rendered: no `boards.run_requests` in the settings overlay\n", out
  end

  def test_migrate_dry_run_then_migrate_then_nothing_left
    FileUtils.mkdir_p(File.join(@config.local_dir, "config"))
    FileUtils.cp_r(File.join(PUBLIC, "run_approvals"), File.join(@config.local_dir, "config", "run_approvals"))
    FileUtils.cp_r(File.join(PUBLIC, "runs"), File.join(@config.local_dir, "runs"))
    supplement = File.join(@root, "supplement.yml")
    File.write(supplement, YAML.dump(1 => { "what" => "First load of beta.", "follows" => "a search probe" }))

    out, err, status = run_cli(["requests", "migrate", "--dry-run", "--supplement", supplement])
    assert_nil status, err
    assert_match(/^\| 1 \| 20261202-load-beta \| beta \| load · beta \| asked \|/, out)
    refute Dir.exist?(A.dir(@config.local_dir))

    out, err, status = run_cli(["requests", "migrate", "--supplement", supplement])
    assert_nil status, err
    assert_match(/\Arequests migrate: 2 read · 2 written · 2 valid · 0 left in the old shape\n/, out)
    assert_match(/^register not rendered: no `boards.run_requests` in the settings overlay$/, out)
    assert_equal "First load of beta.", gateway.find("beta").what
    out, = run_cli(%w[requests migrate])
    assert_equal "requests migrate: nothing to migrate (2 cards in format 3)\n", out

    File.write(File.join(A.dir(@config.local_dir), "bad.yml"), "id: bad\nname: bad\nformat: 2\nruns: []\n")
    _out, err, status = run_cli(%w[requests migrate])
    assert_equal 1, status
    assert_match(/requests migrate: not done/, err)
  end

  def test_withdraw_and_gate_are_the_loop_s_and_only_reduce
    RunRequestSeed.ask!(gateway, kind: "load", scope: "ud")
    RunRequestSeed.ask!(gateway, kind: "load", scope: "skvr")
    with_env("NABU_RUN_BY", "loop") do
      out, err, status = run_cli(["requests", "withdraw", "ud", "--reason", "moot: it ran outside the request"])
      assert_nil status, err
      assert_equal "Withdrew ud: nothing runs under it.\n", out
      out, err, status = run_cli(%w[requests gate])
      assert_nil status, err
      assert_equal "gate marked: 1 asked request(s) expired: skvr\n", out
    end
    assert_equal %w[withdrawn expired], [gateway.find("ud").outcome, gateway.find("skvr").outcome]
    _out, err, status = run_cli(["requests", "withdraw", "skvr", "--reason", "x"])
    assert_equal 1, status
    assert_match(/requests withdraw refused — skvr is ended \(expired\) — not a state this applies to/, err)
  end

  private

  def with_env(name, value)
    original = ENV.fetch(name, nil)
    ENV[name] = value
    yield
  ensure
    ENV[name] = original
  end

  def run_cli(argv)
    original = Nabu::Config.method(:load)
    config = @config
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end
end
