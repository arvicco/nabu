# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The index tier on every search lane of the command line (architecture
# §5, "Index tiers"): with the tier table built, --count, --scan, --near,
# --lemma, the browse and concord read the core by default, --tier print
# the printed books alone and --tier all both (core + print = all on the
# totals); each footer names the tier, and a short page points once at
# the other tier.
class TierLanesCliTest < Minitest::Test
  include TierLibrary

  def run_cli(argv)
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit
      nil
    end
    [out, err]
  end

  def stub_load(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def with_library(built: true, &)
    Dir.mktmpdir("nabu-tier-lanes") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, TIER_SOURCES_YAML)
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      tier_library_seed(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      Nabu::Store::TierRuns.rebuild!(catalog: catalog) if built
      fulltext.disconnect
      catalog.disconnect
      stub_load(config, &)
    end
  end

  def total(out) = out[/^(\d+) passages? (?:match|attest)/, 1].to_i

  def test_count_reads_one_tier_and_all_is_their_sum
    with_library do
      core, = run_cli(%w[search arma --count])
      print, = run_cli(%w[search arma --count --tier print])
      all, = run_cli(%w[search arma --count --tier all])
      assert_equal [3, 3, 6], [total(core), total(print), total(all)]
      assert_match(/^searched the core library/, core)
      assert_match(/^searched the printed books of 1500–1800/, print)
      assert_match(/^searched the whole library/, all)
      assert_match(/^of them in the core 3, in the print tier 3$/, all, "the whole is told in its two parts")
      refute_match(/tier table is not built/, core)
    end
  end

  def test_lemma_count_and_page_read_the_tier
    with_library do
      core, = run_cli(%w[search --lemma arma --count])
      print, = run_cli(%w[search --lemma arma --count --tier print])
      all, = run_cli(%w[search --lemma arma --count --tier all])
      assert_equal total(core) + total(print), total(all)
      assert_equal 3, total(core)
      assert_match(/^of them in the core 3, in the print tier 3$/, all)
      page, = run_cli(%w[search --lemma virumque --tier print])
      assert_match(/urn:nabu:books:d:1/, page)
      refute_match(/urn:nabu:poems:/, page)
      assert_match(/the core tier also has matches/, page, "a short page points once at the other tier")
    end
  end

  def test_scan_and_near_read_the_tier
    with_library do
      scan, = run_cli(%w[search arma --scan --lang lat])
      assert_equal %w[urn:nabu:poems:d:1 urn:nabu:poems:d:2 urn:nabu:hymns:d:1], scan.scan(/^urn:\S+/)
      assert_match(/the print tier also has matches/, scan)
      near, = run_cli(%w[search arma --near virumque])
      assert_equal ["urn:nabu:poems:d:1"], near.scan(/^urn:\S+/)
      assert_match(/searched the core library/, near)
      near, = run_cli(%w[search arma --near virumque --tier all])
      assert_equal 2, near.scan(/^urn:\S+/).size
    end
  end

  def test_concord_total_per_tier
    with_library do
      core, = run_cli(%w[concord arma])
      print, = run_cli(%w[concord arma --tier print])
      all, = run_cli(%w[concord arma --tier all])
      counts = [core, print, all].map { |out| out.scan(/urn:nabu:\w+:d:\d/).size }
      assert_equal [3, 3, 6], counts
      assert_match(/searched the core library/, core)
      assert_match(/searched the printed books of 1500–1800/, print)
    end
  end

  def test_without_the_table_the_lanes_say_they_read_both_tiers
    with_library(built: false) do
      out, = run_cli(%w[search --lemma arma --count])
      assert_equal 6, total(out)
      assert_match(/the tier table is not built, so this read the whole library/, out)
    end
  end
end
