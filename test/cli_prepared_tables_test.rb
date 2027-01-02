# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# A changing sync ends by refreshing the prepared reader tables whose
# refresh costs seconds (the findspot texts, the tier runs, the lemma
# totals); the costly ones stay behind, and `nabu status` and `nabu
# health` say which, naming `rake builders:behind`.
class CLIPreparedTablesTest < Minitest::Test
  def test_a_changing_sync_refreshes_the_cheap_tables_and_status_names_the_rest
    with_library do |config, corpus|
      _out, err, status = with_config(config) { run_cli(%w[rebuild]) }
      assert_nil status, err
      out, = with_config(config) { run_cli(%w[status]) }
      refute_match(/prepared tables behind/, out, "a fresh rebuild leaves nothing behind")

      File.write(File.join(corpus, "three.txt"), "Hymn\nθεά\n")
      _out, err, status = with_config(config) { run_cli(%w[sync corpus --parse-only]) }
      assert_nil status, err

      catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
      source = catalog[:sources].where(slug: "corpus").get(:id)
      assert_includes Nabu::Store::FindspotTexts.stamped(catalog), source, "the findspot texts were refreshed"
      catalog.disconnect

      out, = with_config(config) { run_cli(%w[status]) }
      assert_match(/prepared tables behind the library: passage strata \(1 source\)/, out)
      assert_match(/ — `bundle exec rake builders:behind` refreshes them/, out)
      refute_match(/findspot texts \(/, out)
      refute_match(/tier runs \(/, out)
    end
  end

  private

  def with_library
    Dir.mktmpdir("nabu-cli-prepared") do |root|
      corpus = File.join(root, "canonical", "corpus")
      FileUtils.mkdir_p(corpus)
      File.write(File.join(corpus, "one.txt"), "Iliad\nμῆνιν\nἄειδε\n")
      sources = File.join(root, "sources.yml")
      File.write(sources, "corpus:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: auto\n")
      yield Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                             sources_path: sources, config_path: File.join(root, "config", "nabu.yml")), corpus
    end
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
