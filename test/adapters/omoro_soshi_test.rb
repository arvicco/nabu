# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "tmpdir"

module Adapters
  # omoro-soshi: the Omoro Sōshi on Multilingual Wikisource. Fixture
  # envelopes are real api.php captures (2026-12-26): five book pages
  # (four trimmed — see the fixture README) and the index page, a censused
  # exclusion.
  class OmoroSoshiTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("omoro-soshi")

    def conformance_adapter = Nabu::Adapters::OmoroSoshi.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "omoro-soshi"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(pageid) = documents.find { |d| d.urn.end_with?(":#{pageid}") } || flunk("#{pageid} missing")

    def envelope(pageid) = JSON.parse(File.read(File.join(FIXTURES, "pages", "#{pageid}.json")))

    def song(document, citation)
      document.passages.find { |passage| passage.annotations["citation"] == citation } || flunk("no #{citation}")
    end

    def test_discovery_census
      ids = conformance_adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last.to_i }
      assert_equal [126_280, 233_119, 233_142, 233_155, 233_210], ids.sort
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert_equal :excluded, conformance_adapter.page_class(envelope(126_279)), "the index page"
      assert_equal 22, Nabu::Adapters::OmoroSoshi::BOOKS.size
    end

    def test_an_uncensused_page_is_unrecognized_never_admitted
      Dir.mktmpdir do |dir|
        FileUtils.mkdir_p(File.join(dir, "pages"))
        page = envelope(126_280).merge("title" => "おもろさうし/第二十三")
        File.write(File.join(dir, "pages", "126280.json"), JSON.generate(page))
        adapter = conformance_adapter
        assert_empty adapter.discover(dir).to_a
        skips = adapter.discovery_skips(dir)
        assert_equal [0, 1], [skips.skipped_by_rule, skips.unrecognized]
        assert_equal ["uncensused page: おもろさうし/第二十三"], skips.notes
      end
    end

    def test_a_song_is_the_manuscript_kana_with_its_reading_beside_it
      first = song(doc(126_280), "1-1")
      assert first.text.start_with?("一きこゑ大きみきや／おれて")
      assert first.annotations["reading"].start_with?("一聞得大君ぎや／降れて")
      assert_equal %w[1 1 1 あおりやへが節], first.annotations.values_at("number", "book", "in_book", "melody")
      assert_equal "ryu", first.language
      title = doc(126_280).passages.first
      assert_equal({ "kind" => "title" }, title.annotations)
      assert_equal "きこゑ大ぎみがおもろ 首里王府の御さうし 嘉靖十年 第一", title.text
    end

    def test_the_repeat_mark_span_becomes_the_kana_repeat_mark
      text = doc(233_210).passages.map(&:text).join
      assert_includes text, "のろ〳〵"
      refute_includes text, "<span"
    end

    def test_dance_notation_and_dated_notes_ride_annotations
      assert_equal "＊二てす二てこねる", song(doc(233_119), "9-476").annotations["gestures"]
      notes = song(doc(233_142), "13-762").annotations["notes"]
      assert notes.start_with?("尚清王加那志御代 嘉靖三十二年五月四日")
      assert_includes notes, " / やふその大やくもい"
    end

    def test_upstreams_gaps_are_kept_as_keyed
      book13 = doc(233_142)
      assert_nil song(book13, "13-762").annotations["reading"], "13-762 is keyed with one paragraph"
      numbers = book13.passages.filter_map { |passage| passage.annotations["number"] }
      assert_equal %w[761 762 816 817 819], numbers, "818 is absent upstream"
    end

    def test_the_unnumbered_song_and_its_headings
      book17 = doc(233_155)
      assert_equal(%w[title song heading heading song],
                   book17.passages.map { |passage| passage.annotations["kind"] || "song" })
      extra = song(book17, "17-番外")
      assert_nil extra.annotations["number"]
      assert_equal "番外", extra.annotations["section"]
      assert extra.text.start_with?("一あかいんこか")
    end

    def test_book_22_carries_its_occasions_and_the_1710_colophon
      book22 = doc(233_210)
      assert_equal 47, book22.metadata["songs"]
      assert_equal "稲の穂祭之時おもろ", song(book22, "22-1508").annotations["section"]
      colophon = book22.passages.select { |passage| passage.annotations["kind"] == "colophon" }
      assert_equal 17, colophon.size
      assert(colophon.all? { |passage| passage.language == "jpn" })
      assert_includes colophon.map(&:text), "〇大清康熙四十九年庚寅"
      assert_includes colophon.map(&:text), "摂政 越来王子朝奇"
    end

    def test_dates_and_places_feed_the_structured_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["omoro-soshi"]
      book1 = doc(126_280).metadata
      assert_equal [1531, 1531, "composition"], book1["date"].values_at("not_before", "not_after", "class")
      assert_equal [1531, 1623], doc(233_210).metadata["date"].values_at("not_before", "not_after")
      assert_equal [1623, 1623], doc(233_119).metadata["date"].values_at("not_before", "not_after")
      assert_match(/\AShuri/, book1["place"])
      assert_equal "omoro", book1.dig("facets", "genre", "value")
    end

    def test_the_registry_row_waits_unwired
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["omoro-soshi"]
      assert_equal Nabu::Adapters::OmoroSoshi, entry.adapter_class
      assert entry.wired, "wired after the verified first sync of 2026-12-26"
    end

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "omoro-soshi", name: "Omoro Soshi",
                                          adapter_class: "Nabu::Adapters::OmoroSoshi", license_class: "attribution")
      load = lambda {
        Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES,
                                                                                            full: true)
      }
      assert_equal 5, load.call.added
      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      load.call
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
    end
  end
end
