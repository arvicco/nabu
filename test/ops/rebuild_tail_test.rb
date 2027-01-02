# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Ops::RebuildTail — the stages a full rebuild runs on the library it
# built, so nothing is left to run after it. The whole tail runs inside
# the CLI rebuild tests; these pin the two stages whose outcome decides
# the run: a failing verification fails it (its verdict kept on the row),
# and a backup the box cannot take is one line, never a failure.
module Ops
  class RebuildTailTest < Minitest::Test
    Verify = Nabu::Ops::RebuildVerify

    def setup
      @root = Dir.mktmpdir("nabu-rebuild-tail")
      @lines = []
    end

    def teardown
      FileUtils.remove_entry(@root)
    end

    def config(backup_target: nil)
      config = Nabu::Config.new(canonical_dir: File.join(@root, "canonical"), db_dir: File.join(@root, "db"),
                                sources_path: File.join(@root, "sources.yml"),
                                config_path: File.join(@root, "config", "nabu.yml"))
      config.define_singleton_method(:backup_target) { backup_target }
      config
    end

    def tail(config)
      Nabu::Ops::RebuildTail.new(config: config, registry: Nabu::SourceRegistry.new({}),
                                 out: ->(line) { @lines << line })
    end

    def test_the_full_tail_runs_in_order_and_the_incremental_keeps_two_stages
      full = tail(config).stages(lanes: [])
      assert_equal %i[form_tables replay_findings embed_census library_state verify backup], full.map(&:key)
      assert_equal %i[projection closing closing closing closing closing], full.map(&:group)
      incremental = tail(config).stages(mode: :incremental)
      assert_equal %i[form_tables library_state], incremental.map(&:key)
    end

    def test_a_failing_verification_fails_the_stage_and_keeps_its_verdict
      cfg = config
      FileUtils.mkdir_p(cfg.db_dir)
      Nabu::Store.connect(cfg.catalog_path).tap { |db| Nabu::Store.migrate!(db) }.disconnect
      ledger = Nabu::Store::Ledger.open!(cfg.history_path)
      run_id = Nabu::Store::RebuildRuns.start!(ledger, mode: "full", planned_stages: %w[verify])
      ledger.disconnect
      report = Verify::Report.new(checks: [Verify::Check.new(name: "run", status: :pass, detail: "ok"),
                                           Verify::Check.new(name: "counts", status: :fail, detail: "lost")],
                                  census_path: nil, seconds: 0.0)
      original = Verify.instance_method(:run!)
      Verify.define_method(:run!) { report }
      error = begin
        assert_raises(Nabu::Error) { tail(cfg).verify(run_id) }
      ensure
        Verify.define_method(:run!, original)
      end

      assert_equal "verify: 1 check(s) failed — counts (the lines above say why)", error.message
      ledger = Nabu::Store.connect(cfg.history_path, readonly: true)
      assert_equal "verify FAILED: 1 pass, 0 warn, 1 fail, 0 skip",
                   ledger[Nabu::Store::RebuildRuns::TABLE].where(id: run_id).get(:verdict)
    ensure
      ledger&.disconnect
    end

    def test_no_backup_target_is_one_line_and_no_failure
      assert_nil tail(config).backup
      assert_match(/backup: skipped — no backup target configured/, @lines.last)
    end

    def test_a_refused_backup_is_one_line_and_no_failure
      cfg = config(backup_target: File.join(@root, "not-mounted", "nabu"))
      assert_nil tail(cfg).backup, "the mount guard refuses; the run stands"
      assert_match(/backup: not taken — .*`nabu status` keeps saying a backup is owed/, @lines.last)
    end
  end
end
