# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"

module Adapters
  # zkt-wikisource: the Khitan small-script inscriptions on Multilingual
  # Wikisource. Fixture envelopes are real api.php captures (2026-12-26),
  # 6 of the 8 censused pages, whole.
  class ZktWikisourceTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("zkt-wikisource")

    def conformance_adapter = Nabu::Adapters::ZktWikisource.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "zkt-wikisource"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn.end_with?(":#{pageid}") } || flunk("#{pageid} missing")

    def envelope(pageid) = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json")))

    def test_discovery_census
      ids = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last.to_i }
      assert_equal [287_389, 288_001, 327_698, 327_877, 327_889, 327_890], ids.sort
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_equal 8, Nabu::Adapters::ZktWikisource::WORKS.size, "the census: all 8 category members"
    end

    def test_an_uncensused_page_is_unrecognized_never_admitted
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "pages"))
        page = envelope(327_889).merge("title" => "A page the census has not read")
        File.write(File.join(dir, "pages", "327889.json"), JSON.generate(page))
        adapter = conformance_adapter
        assert_empty adapter.discover(dir).to_a
        skips = adapter.discovery_skips(dir)
        assert_equal [0, 1], [skips.skipped_by_rule, skips.unrecognized]
        assert_equal ["uncensused page: A page the census has not read"], skips.notes
      end
    end

    def test_one_passage_per_column_with_the_column_number
      xuanyi = doc(327_698)
      assert_equal 31, xuanyi.passages.size, "the cover inscription and 30 columns"
      cover = xuanyi.passages.first
      assert_equal "zkt", cover.language
      assert_equal "Inscription on epitaph cover in seal script Khitan characters", cover.annotations["label"]
      assert_equal "𘰷𘭨𘯐 𘱤𘱤 𘱗𘱮 𘬝𘰭 𘱚𘲦𘲫 𘲽𘰄 𘭘𘳕", cover.text
      assert_equal "30", xuanyi.passages.last.annotations["column"]
    end

    def test_lost_and_damaged_glyphs_stay_as_keyed
      shilu = doc(327_877)
      assert_equal 14, shilu.passages.size
      assert(shilu.passages.any? { |passage| passage.text.include?("□") && passage.text.include?("⊠") })
    end

    def test_the_langjun_stele_carries_its_chinese_text
      langjun = doc(287_389)
      assert_equal({ "zkt" => 6, "lzh" => 3 }, langjun.passages.map(&:language).tally)
      chinese = langjun.passages.find { |passage| passage.text.start_with?("大金") }
      assert_includes chinese.text, "時天會十二年歲次甲寅仲冬十有四日"
      refute_includes chinese.text, "<small>", "tags drop to their text"
      assert_equal "Seal script heading", langjun.passages.find { |p| p.text.start_with?("《") }.annotations["label"]
    end

    def test_dates_places_and_bases_feed_the_structured_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["zkt-wikisource"]
      xuanyi = doc(327_698).metadata
      assert_equal [1101, 1101, "composition"], xuanyi["date"].values_at("not_before", "not_after", "class")
      assert_equal "Yelü Gu (耶律固)", xuanyi["author"]
      assert_match(/\ADaniel Kane, The Kitan Language and Script/, xuanyi["base_edition"])
      assert_equal "epitaph", xuanyi.dig("facets", "genre", "value")
      assert_match(/Liaoning Provincial Museum/, xuanyi["place"])
      assert_equal [1173, 1173], doc(327_890).metadata["date"].values_at("not_before", "not_after")
    end

    def test_the_registry_row_waits_unwired
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["zkt-wikisource"]
      assert_equal Nabu::Adapters::ZktWikisource, entry.adapter_class
      assert entry.wired, "wired after the verified first sync of 2026-12-26"
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "zkt-wikisource", name: "Khitan Wikisource",
                                          adapter_class: "Nabu::Adapters::ZktWikisource",
                                          license_class: "attribution")
      load = lambda {
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      }
      assert_equal 6, load.call.added
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      load.call
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
