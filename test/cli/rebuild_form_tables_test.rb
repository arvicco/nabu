# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Both rebuild flavors close by building define's precompiled form tables
# (Query::FormTables, through Ops::RebuildEntry): the file is f(canonical)
# only, so a rebuild leaves it describing the tree it rebuilt from.
class RebuildFormTablesTest < Minitest::Test
  TABLES = Nabu::Query::FormTables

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

  # One tiny wired corpus plus the LiLa dump under canonical/lila.
  def with_rebuild_env
    Dir.mktmpdir("nabu-rebuild-form-tables") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      lila = File.join(root, "canonical", "lila", "rdf", "lemmaBank.ttl")
      FileUtils.mkdir_p(File.dirname(lila))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl"), lila)
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: true\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      with_config(config) { yield config }
    end
  end

  def lane_status(config, lane)
    TABLES.status(lane, path: config.form_tables_path, canonical_dir: config.canonical_dir)
  end

  def test_a_full_rebuild_builds_the_form_tables
    with_rebuild_env do |config|
      out, err, status = run_cli(%w[rebuild])
      assert_nil status, err
      assert_equal :fresh, lane_status(config, "lat")
      assert_equal :no_source, lane_status(config, "san")
      assert_match(/form tables: san no source file · lat built \d+ keys/, out)
      # The close also builds the lemma surface-form table's form index
      # (Query::LemmaFormIndex), which the index rebuild re-creates bare.
      assert_match(/lemma form index: built/, out)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      assert Nabu::Query::LemmaFormIndex.present?(fulltext)
      fulltext.disconnect
    end
  end

  def test_an_incremental_rebuild_keeps_fresh_tables_and_rebuilds_moved_ones
    with_rebuild_env do |config|
      run_cli(%w[rebuild])
      out, err, status = run_cli(%w[rebuild --incremental])
      assert_nil status, err
      assert_match(/form tables: san no source file · lat kept \d+ keys/, out)
      assert_match(/lemma form index: (built|present)/, out)
      kept = TABLES.counts(config.form_tables_path, "lat")
      assert_operator kept[:keys], :>, 0
      File.write(TABLES.source_path("lat", config.canonical_dir), "@prefix lila: <x> .\n")
      assert_equal :stale, lane_status(config, "lat")
      # A moved source that yields no key where the lane held rows is an
      # error (the builders' law): the rebuild fails and the rows stay.
      _out, err, status = run_cli(%w[rebuild --incremental])
      assert_equal 1, status
      assert_match(/form tables \(lat\): .*the old rows are kept — lemmaBank\.ttl yields no key/, err)
      assert_equal kept, TABLES.counts(config.form_tables_path, "lat")
      assert_equal :stale, lane_status(config, "lat"), "the kept lane is never served as fresh"
    end
  end

  # An empty build on a lane that held nothing is honest: built, 0 keys.
  def test_a_source_that_yields_nothing_builds_an_empty_fresh_lane
    with_rebuild_env do |config|
      File.write(TABLES.source_path("lat", config.canonical_dir), "@prefix lila: <x> .\n")
      out, err, status = run_cli(%w[rebuild])
      assert_nil status, err
      assert_match(/lat built 0 keys/, out)
      assert_equal :fresh, lane_status(config, "lat")
    end
  end
end
