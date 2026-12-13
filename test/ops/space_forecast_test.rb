# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

module Ops
  # Nabu::Ops::SpaceForecast — free disk against the largest whole-library
  # pass: the whole-index shadow (priced at the fulltext file's size) and
  # the drop-first full rebuild (its headroom share beyond the drop). Free
  # space is a seam; df is never asked.
  class SpaceForecastTest < Minitest::Test
    include StoreTestDB

    SpaceForecast = Nabu::Ops::SpaceForecast
    MIB = 1024 * 1024

    def setup
      @root = Dir.mktmpdir("nabu-space")
      @db = File.join(@root, "db")
      FileUtils.mkdir_p(@db)
      File.write(File.join(@db, "catalog.sqlite3"), "c" * (4 * MIB))
      File.write(File.join(@db, "fulltext.sqlite3"), "f" * (8 * MIB))
      FileUtils.mkdir_p(File.join(@root, "canonical"))
      @config = Nabu::Config.new(canonical_dir: File.join(@root, "canonical"), db_dir: @db,
                                 sources_path: File.join(@root, "config", "sources"),
                                 config_path: File.join(@root, "config", "nabu.yml"))
    end

    def teardown
      FileUtils.remove_entry(@root)
    end

    def test_the_shadow_is_priced_at_the_fulltext_size
      pass = SpaceForecast.shadow_pass(fulltext_path: @config.fulltext_path)
      assert_equal 8 * MIB, pass.need
      assert_match(/fulltext file's size/, pass.basis)
    end

    def test_the_rebuild_needs_its_headroom_beyond_the_drop
      pass = SpaceForecast.rebuild_pass(catalog_path: @config.catalog_path, fulltext_path: @config.fulltext_path,
                                        canonical_dir: @config.canonical_dir)
      assert_equal (12 * MIB * 0.25).round, pass.need
    end

    def test_the_verdict_names_the_largest_pass_and_is_short_below_it
      verdict = SpaceForecast.verdict(config: @config, free: ->(_) { 5 * MIB })
      assert_equal "the whole-index shadow", verdict.largest.name
      assert_predicate verdict, :short?
      assert_match(/⚠ disk: 5\.0 MiB free; the largest pass, the whole-index shadow, needs ≈ 8\.0 MiB/, verdict.line)
      assert_match(/3\.0 MiB short/, verdict.line)

      roomy = SpaceForecast.verdict(config: @config, free: ->(_) { 100 * MIB })
      refute_predicate roomy, :short?
      refute_match(/⚠/, roomy.line)
    end

    def test_the_stage_ledger_supplies_the_passes_last_wall_time
      ledger = ledger_test_db
      Nabu::Store::StageTimings.record!(ledger, kind: "index", scope: "corpus", stage: "fts_shadow",
                                                seconds: 4_412.0, rows: 95_000_000)
      pass = SpaceForecast.shadow_pass(fulltext_path: @config.fulltext_path, ledger: ledger)
      assert_match(/last ran 73m32s/, pass.basis)
    end

    def test_the_shadow_preflight_refuses_when_short_and_passes_with_room
      error = assert_raises(SpaceForecast::Short) do
        SpaceForecast.check_shadow!(fulltext_path: @config.fulltext_path, free: ->(_) { 2 * MIB })
      end
      assert_match(/whole-index shadow needs ≈ 8\.0 MiB .* 2\.0 MiB is free — 6\.0 MiB short/, error.message)

      assert_nil SpaceForecast.check_shadow!(fulltext_path: @config.fulltext_path, free: ->(_) { 9 * MIB })
      assert_nil SpaceForecast.check_shadow!(fulltext_path: @config.fulltext_path, free: ->(_) {}),
                 "unreadable free space checks nothing"
    end

    def test_free_bytes_reads_the_nearest_existing_ancestor
      assert_operator SpaceForecast.free_bytes(File.join(@root, "not", "yet")), :positive?
    end
  end
end
