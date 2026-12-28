# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Search by index tier (architecture §5, "Index tiers"): default plain
# text search reads the core; --tier print reads the printed books of
# 1500–1800, --tier all both; --source reads its own tier; the footer
# names the tier, a short page points once at the other tier, and "no
# matches" says where it looked.
class SearchTierCliTest < Minitest::Test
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

  def with_library(fuzzy_slugs: nil, &)
    Dir.mktmpdir("nabu-tier-search") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        books:
          adapter: TestAdapter
          tier: print
          tier_reason: "early-modern print: the books themselves"
        poems:
          adapter: TestAdapter
          tier: core
          tier_reason: "date line: all before 1500"
      YAML
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil,
                                    **(fuzzy_slugs ? { fuzzy_slugs: fuzzy_slugs } : {}))
      fulltext.disconnect
      catalog.disconnect
      stub_load(config, &)
    end
  end

  def seed(catalog)
    { "poems" => ["arma virumque cano", "troiae qui primus"],
      "books" => ["arma virumque cano reprinted", "of mans first disobedience"] }.each do |slug, texts|
      source = catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
      document = catalog[:documents].insert(source_id: source, urn: "urn:nabu:#{slug}:d", title: slug,
                                            language: "lat", content_sha256: slug, revision: 1, withdrawn: false)
      texts.each_with_index do |text, i|
        catalog[:passages].insert(document_id: document, urn: "urn:nabu:#{slug}:d:#{i + 1}", sequence: i,
                                  language: "lat", text: text, text_normalized: text, content_sha_raw: "#{slug}#{i}",
                                  revision: 1, withdrawn: false, annotations_json: "{}")
      end
    end
  end

  def test_default_search_reads_the_core_and_names_it
    with_library do
      out, = run_cli(%w[search virumque])
      assert_match(/^urn:nabu:poems:d:1/, out)
      refute_match(/urn:nabu:books:/, out)
      assert_match(/searched the core library/, out)
      assert_match(/the print tier also has matches \(the printed books of 1500–1800\)/, out,
                   "a short page probes the other tier once")
    end
  end

  # A scoped lane whose own index holds a print source reads the core by
  # leaving that source out, never by naming every core source in an OR
  # (TierScope.scoped_read) — here the fuzzy lane over both tiers.
  def test_a_scoped_lane_holding_a_print_source_leaves_it_out_of_the_core_read
    with_library(fuzzy_slugs: %w[books poems]) do
      seen = []
      original = Nabu::Query::Fuzzy.instance_method(:run)
      Nabu::Query::Fuzzy.define_method(:run) do |fragment, **kwargs|
        seen << kwargs.slice(:sources, :exclude_sources)
        original.bind_call(self, fragment, **kwargs)
      end
      begin
        out, = run_cli(%w[search rumque --fuzzy])
      ensure
        Nabu::Query::Fuzzy.define_method(:run, original)
      end
      assert_match(/urn:nabu:poems:d:1/, out)
      refute_match(/urn:nabu:books:/, out)
      assert_equal({ sources: nil, exclude_sources: %w[books] }, seen.first)
    end
  end

  def test_tier_print_and_all
    with_library do
      out, = run_cli(%w[search virumque --tier print])
      assert_match(/^urn:nabu:books:d:1/, out)
      refute_match(/urn:nabu:poems:/, out)
      assert_match(/searched the printed books of 1500–1800/, out)
      assert_match(/the core tier also has matches/, out)
      out, = run_cli(%w[search virumque --tier all])
      assert_match(/^urn:nabu:books:d:1/, out)
      assert_match(/^urn:nabu:poems:d:1/, out)
      assert_match(/searched the whole library/, out)
      refute_match(/also has matches/, out)
    end
  end

  def test_no_matches_names_the_tier_and_points_to_the_other
    with_library do
      out, = run_cli(%w[search disobedience])
      assert_match(/^no matches in the core library/, out)
      assert_match(/the print tier also has matches/, out)
    end
  end

  def test_a_named_source_reads_its_own_tier
    with_library do
      out, = run_cli(%w[search disobedience --source books])
      assert_match(/^urn:nabu:books:d:2/, out)
      assert_match(/searched the printed books of 1500–1800/, out)
    end
  end

  def test_tier_beside_a_lane_it_does_not_reach_is_refused
    with_library do
      _out, err = run_cli(%w[search virumque --tier print --withdrawn])
      assert_match(/--tier chooses the part of the library a text search reads; the --withdrawn lane is not a /,
                   err)
    end
  end

  def test_count_without_the_tier_table_reads_both_tiers_and_says_so
    with_library do
      out, = run_cli(%w[search virumque --count])
      assert_match(/^2 passages match/, out)
      assert_match(/searched the core library/, out)
      assert_match(/the tier table is not built, so this read the whole library, not the core library alone/, out)
    end
  end
end
