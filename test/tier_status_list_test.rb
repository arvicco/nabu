# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The index tier on the two census views (architecture §5, "Index
# tiers"): `nabu list` marks a print source's row and `nabu status`
# carries a tier column while any shown row is print; `--tier core|print`
# narrows either view; `status SOURCE` names the tier in words.
class TierStatusListTest < Minitest::Test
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

  def with_rig
    Dir.mktmpdir("nabu-tiers") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        books:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          tier: print
          tier_reason: "early-modern print: the books themselves"
        tablets:
          adapter: TestAdapter
          wired: true
          sync_policy: manual
          tier: core
          tier_reason: "date line: all before 1500"
      YAML
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      seed(config)
      yield config
    end
  end

  def seed(config)
    catalog = Nabu::Store.connect(config.catalog_path)
    Nabu::Store.migrate!(catalog)
    Nabu::Store.setup!(catalog)
    { "books" => "en", "tablets" => "akk" }.each do |slug, lang|
      id = catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter",
                                    license_class: "open", enabled: true)
      doc = catalog[:documents].insert(source_id: id, urn: "urn:nabu:#{slug}:d", title: "d", language: lang,
                                       content_sha256: "x", revision: 1)
      catalog[:passages].insert(document_id: doc, urn: "urn:nabu:#{slug}:d:1", sequence: 0, language: lang,
                                text: "a", text_normalized: "a", content_sha_raw: "x", revision: 1)
    end
    Nabu::Store::SourceStats.derive!(catalog, note: "test seed")
    catalog.disconnect
  end

  def test_list_marks_the_print_row_and_counts_the_tier
    with_rig do |config|
      out, _err, status = with_config(config) { run_cli(%w[list --all]) }
      assert_nil status
      assert_match(/^books\s+docs=1 pass=1  langs=en  license=open  tier=print$/, out)
      assert_match(/^tablets\s+docs=1 pass=1  langs=akk  license=open$/, out)
      assert_match(/print tier \(printed books of 1500–1800\): 1 source, 1 passages/, out)
    end
  end

  def test_list_tier_narrows_the_census
    with_rig do |config|
      out, = with_config(config) { run_cli(%w[list --all --tier print]) }
      assert_match(/^books/, out)
      refute_match(/^tablets/, out)
      out, = with_config(config) { run_cli(%w[list --all --tier core]) }
      assert_match(/^tablets/, out)
      refute_match(/^books/, out)
    end
  end

  def test_status_carries_a_tier_column_and_narrows_by_tier
    with_rig do |config|
      out, = with_config(config) { run_cli(%w[status --all]) }
      assert_match(%r{^books\s+m\s+print\s+UNPROBED\s+1/1}, out)
      assert_match(%r{^tablets\s+m\s{9}UNPROBED\s+1/1}, out)
      out, = with_config(config) { run_cli(%w[status --all --tier core]) }
      assert_match(/^tablets/, out)
      refute_match(/^books/, out)
      refute_match(/ print /, out, "no tier column when no shown row is print")
    end
  end

  def test_status_detail_names_the_tier_in_words
    with_rig do |config|
      out, = with_config(config) { run_cli(%w[status books]) }
      assert_match(/tier:\s+print — printed books of 1500–1800/, out)
      out, = with_config(config) { run_cli(%w[status tablets]) }
      assert_match(/tier:\s+core — the core library/, out)
    end
  end

  def test_an_unknown_tier_is_refused
    with_rig do |config|
      _out, err, status = with_config(config) { run_cli(%w[list --tier everything]) }
      refute_nil status
      assert_match(/core, print/, err)
    end
  end
end
