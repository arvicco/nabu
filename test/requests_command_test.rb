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

  def test_reprice_rewrites_asked_cards_only_and_never_a_state
    register_sources("erab", "vnsk", "ud")
    over = RunRequestSeed.ask!(gateway, kind: "load", scope: "erab", hours: 2)
    under = RunRequestSeed.ask!(gateway, kind: "load", scope: "vnsk", hours: 2)
    ended = RunRequestSeed.ask!(gateway, kind: "load", scope: "ud", hours: 2)
    gateway.withdraw!(ended.name, reason: "moot", started_by: "loop", terminal: false)
    before = File.binread(gateway.find("ud").path)

    out, err, status = with_pricer("erab" => 4_020.0, "vnsk" => 1_283.0) { run_cli(%w[requests reprice]) }
    assert_nil status, err
    assert_includes out, "erab: ~1h07m, limit 3h30m — priced 1h07m, over the 30m line and over the phase allowance " \
                         "for longer jobs (1h) by itself\n"
    assert_match(/^vnsk: ~21m23s, limit 1h15m — priced under the line today \(~21m23s\); kept because the owner /,
                 out)
    assert_match(/^register not rendered: no `boards.run_requests`/, out)

    erab = gateway.find(over.name)
    assert_equal ["asked", 4_020.0, "planted price of load erab", 12_600.0, 900_000, 10],
                 [erab.state, erab.estimate_seconds, erab.basis, erab.limit_seconds, erab.changes["disk_bytes"],
                  erab.changes["documents"]]
    assert_match(/\A3× the estimate of 1h07m, rounded up to 3h30m; /, erab.limit_reason)
    assert_equal [1, false], erab.priced.values_at("rule_version", "under_line")
    assert_equal ["limit at filing: 2h, three times the estimate"], erab.reconstructed
    vnsk = gateway.find(under.name)
    assert_equal ["asked", true], [vnsk.state, vnsk.priced["under_line"]]
    assert_equal before, File.binread(gateway.find("ud").path), "an ended card is never touched"

    with_pricer("erab" => 4_020.0, "vnsk" => 1_283.0) { run_cli(%w[requests reprice]) }
    assert_equal ["limit at filing: 2h, three times the estimate"], gateway.find(over.name).reconstructed,
                 "a second reprice adds nothing but the priced stamp"
  end

  # On a copy of the real records (migrated as the main session will): the
  # four asked cards are re-priced, the twelve ended ones keep every byte,
  # and every state stays as it was.
  def test_reprice_on_a_copy_of_the_real_cards
    skip "restricted fixture absent (public clone)" unless Nabu::TestSupport.local_fixtures?("run-requests-2026-12-23")

    require "nabu/ops/run_request_migration"
    real = Nabu::TestSupport.local_fixtures("run-requests-2026-12-23")
    migration_dir = Nabu::Ops::RunRequestMigration.old_dir(@config.local_dir)
    FileUtils.mkdir_p(File.dirname(migration_dir))
    FileUtils.cp_r(File.join(real, "run_approvals"), migration_dir)
    FileUtils.cp_r(File.join(real, "runs"), File.join(@config.local_dir, "runs"))
    # The migration joins the ledger's run rows, written in the box's zone.
    FileUtils.cp(File.join(real, "history.sqlite3"), @config.history_path)
    register_sources("skvr", "erab", "giellalt-corpus", "vnsk")
    previous = ENV.fetch("TZ", nil)
    ENV["TZ"] = "Europe/Berlin"
    out, err, status = run_cli(["requests", "migrate", "--supplement", File.join(real, "supplement.yml")])
    ENV["TZ"] = previous
    assert_nil status, "#{out}#{err}"
    before = snapshot(A.dir(@config.local_dir))

    prices = { "skvr" => 1_519.0, "erab" => 4_020.0, "giellalt-corpus" => 1_320.0, "vnsk" => 1_283.0 }
    out, err, status = with_pricer(prices) { run_cli(%w[requests reprice]) }
    assert_nil status, err
    after = snapshot(A.dir(@config.local_dir))
    changed = after.keys.reject { |name| after[name] == before[name] }.sort
    assert_equal %w[erab.yml giellalt-corpus.yml skvr.yml vnsk.yml], changed, out
    cards = gateway.all
    assert_equal [4, 12], [cards.count(&:asked?), cards.count(&:ended?)]
    expected = { "skvr" => [5_400.0, true], "erab" => [12_600.0, false], "giellalt-corpus" => [4_500.0, true],
                 "vnsk" => [4_500.0, true] }
    expected.each do |name, (limit, under)|
      card = gateway.find(name)
      assert_equal [limit, under, "limit at filing: 2h, asked by the loop"],
                   [card.limit_seconds, card.priced["under_line"], card.reconstructed.last], name
      assert card.changes["disk_bytes"], "#{name}: the disk figure is written"
    end
    assert_equal "priced under the line today (~25m19s); kept because the owner has not answered",
                 gateway.find("skvr").why_asked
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

  private

  def with_env(name, value)
    original = ENV.fetch(name, nil)
    ENV[name] = value
    yield
  ensure
    ENV[name] = original
  end

  # -- requests reprice (the ask rule's prices on the asked cards) ------------------

  # The pricer `reprice` reads, planted: +seconds+ by scope.
  class PlantedPricer
    def initialize(seconds) = @seconds = seconds

    def price(kind:, scope:, passages: nil)
      seconds = @seconds.fetch(scope)
      Nabu::Ops::RunPricing::Price.new(seconds: seconds, note: "planted price of #{kind} #{scope}",
                                       changes: { "passages" => passages || 1_000, "disk_bytes" => 900_000 })
    end

    def rates = Nabu::Ops::RunPricing::RateTable.from(nil, today: Date.new(2026, 12, 23))
  end

  def with_pricer(seconds)
    original = Nabu::RunsCLI.control_seams
    Nabu::RunsCLI.control_seams = { pricer: PlantedPricer.new(seconds) }
    yield
  ensure
    Nabu::RunsCLI.control_seams = original
  end

  def snapshot(dir) = Dir.glob(File.join(dir, "*.yml")).to_h { |path| [File.basename(path), File.binread(path)] }

  # The sources the asked cards name, registered in the test's world (a
  # request's scope is resolved against the registry before it is priced).
  def register_sources(*slugs)
    FileUtils.mkdir_p(File.dirname(@config.sources_path))
    File.write(@config.sources_path, slugs.map { |slug| "#{slug}:\n  adapter: TestAdapter\n" }.join)
  end

  # reprice rewrites the estimate, basis, changes and limit on ASKED cards
  # only and never changes a state; a card the price now puts under the
  # line stays asked and says why; the limit asked at filing is kept.
end
