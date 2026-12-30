# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"
require "support/adapter_conformance"

module Adapters
  # antwerp-deeds — The Little Hands of Antwerp (Kestemont et al., Zenodo
  # 23840544 v1.0.1, CC BY 4.0): Middle Dutch deeds of the aldermen of
  # Antwerp, 1300–1357, transcribed in Transkribus. One document per deed
  # from the record's transcriptions.zip, read in-process; one passage per
  # text region, its lines joined by line breaks.
  # Fixture: a verbatim-member trim of the real zip — three deeds (two dated
  # to the day, one to the year only, the last with two regions and on
  # upstream's exclusion list), one blank page (skipped by rule) and one of
  # the plain-text exports (the rejected grain).
  class AntwerpDeedsTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("antwerp-deeds")
    URN = "urn:nabu:antwerp-deeds"
    ADAPTER = Nabu::Adapters::AntwerpDeeds

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "antwerp-deeds"
    def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(key) = documents.find { |d| d.urn == "#{URN}:#{key}" } || flunk("#{key} missing")

    # --- discover + the rejected grains ---------------------------------------

    def test_discovers_one_document_per_transcribed_deed
      ids = conformance_adapter.discover(FIXTURES).map(&:id)
      assert_equal %W[#{URN}:0001_01_01_1332-01 #{URN}:0005_01_02_1341-01 #{URN}:0450_XX_XX_1347-01], ids
    end

    def test_text_exports_and_blank_pages_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 2, skips.skipped_by_rule, "one deeds-txt export + one blank page"
      assert_equal 0, skips.unrecognized
      assert(skips.notes.any? { |note| note.include?("deeds-txt/deeds-txt/0005_01_02_1341-01.txt") })
      assert(skips.notes.any? { |note| note.include?("0468_22_02_1331-01.xml") && note.include?("no transcribed") })
    end

    def test_a_workdir_without_the_zip_discovers_nothing
      Dir.mktmpdir do |dir|
        assert_empty conformance_adapter.discover(dir).to_a
      end
    end

    # --- parse ------------------------------------------------------------------

    def test_a_deed_is_one_passage_per_region_with_line_breaks_kept
      deed = doc("0005_01_02_1341-01")
      assert_equal 1, deed.size
      region = deed.passages.first
      assert_equal "#{URN}:0005_01_02_1341-01:r1", region.urn
      assert_equal "dum", region.language
      assert region.text.start_with?(
        "Wi jan wilmaer en̄ woutre vanden brueke scepenē Antwʼpen maken cond dat vore ons\n" \
        "quā arnoud vandʼ lischt en̄ gaf om gode den goedshuise vandʼ siekeʼ jn Antwʼpen die sesse\n"
      )
      assert region.text.end_with?("tech op onser vrouwē auont tʼ lichtmiessen")
      assert_equal 7, region.annotations.fetch("lines")
    end

    def test_the_search_form_rejoins_words_split_at_a_line_end
      region = doc("0005_01_02_1341-01").passages.first
      assert_includes region.text, "vier-\ntech"
      assert_includes region.text_normalized, "viertech"
      assert_equal "a b", ADAPTER.search_source("a\nb")
    end

    def test_a_two_region_page_cites_each_region_in_reading_order
      deed = doc("0450_XX_XX_1347-01")
      assert_equal %W[#{URN}:0450_XX_XX_1347-01:r1 #{URN}:0450_XX_XX_1347-01:r2], deed.passages.map(&:urn)
      assert_equal 17, deed.passages.first.annotations.fetch("lines")
      assert deed.passages.last.text.start_with?("h\ng aes ah dindens ep-\n")
    end

    def test_unclear_tags_ride_the_passage
      region = doc("0001_01_01_1332-01").passages.first
      assert_equal 1, region.annotations.fetch("unclear").size
    end

    # --- metadata: the date in the file name, the place, the exclusion list -------

    def test_the_file_name_dates_the_deed_to_the_day_in_new_style
      meta = doc("0005_01_02_1341-01").metadata
      # The deed's own clause: "M . CCC . en vier-/tech op onser vrouwen
      # avont ter lichtmissen" — the eve of Candlemas 1340 in the Brabant
      # (Easter) style, 1 February 1341 in the modern year.
      assert_equal({ "not_before" => 1341, "not_after" => 1341, "raw" => "1341-02-01" }, meta.fetch("date"))
      assert_equal "1341-02-01", meta.fetch("date_iso")
      assert_equal({ "not_before" => 1332, "not_after" => 1332, "raw" => "1332-01-01" },
                   doc("0001_01_01_1332-01").metadata.fetch("date"))
    end

    def test_a_deed_dated_to_the_year_only_says_so
      meta = doc("0450_XX_XX_1347-01").metadata
      assert_equal({ "not_before" => 1347, "not_after" => 1347, "raw" => "1347" }, meta.fetch("date"))
      refute meta.key?("date_iso")
    end

    def test_every_deed_is_placed_at_antwerp_and_carries_its_upstream_id
      meta = doc("0005_01_02_1341-01").metadata
      assert_equal "Antwerp", meta.fetch("orig_place")
      assert_equal "0005_01_02_1341-01", meta.fetch("upstream_id")
      assert_equal "0005_01_02_1341-01.jpg", meta.fetch("image")
      assert_match(/Hand of Antwerp v10/, meta.fetch("transcription"))
      assert_equal "Antwerp, aldermen's deed, 1 February 1341", doc("0005_01_02_1341-01").title
      assert_equal "Antwerp, aldermen's deed, 1347", doc("0450_XX_XX_1347-01").title
    end

    def test_deeds_on_upstreams_exclusion_list_are_marked
      assert_match(/damaged or illegible/, doc("0450_XX_XX_1347-01").metadata.fetch("upstream_excluded"))
      refute doc("0005_01_02_1341-01").metadata.key?("upstream_excluded")
      assert_equal 8, ADAPTER::EXCLUDED.size
    end

    def test_antwerp_deeds_registers_the_structured_dating_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("antwerp-deeds")
    end

    # --- manifest + registry ----------------------------------------------------

    def test_manifest_records_the_licence_and_the_doi
      manifest = ADAPTER.manifest
      assert_equal "antwerp-deeds", manifest.id
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC BY 4.0"
      assert_includes manifest.license, "10.5281/zenodo.23840544"
      assert_equal "page-xml", manifest.parser_family
    end

    def test_registry_row_is_unwired_and_manual
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["antwerp-deeds"]
      refute_nil entry
      refute entry.wired, "wired only after the first real sync is verified"
      assert_equal "manual", entry.sync_policy
      assert_equal ADAPTER, entry.adapter_class
    end

    def test_load_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "antwerp-deeds", name: "Antwerp deeds",
                                          adapter_class: "Nabu::Adapters::AntwerpDeeds",
                                          license_class: "attribution")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 3, first.added
      assert_equal 4, db[:passages].count
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 3, second.skipped
      assert_equal 4, db[:passages].count
      assert_equal [1], db[:passages].distinct.select_map(:revision)
    ensure
      db&.disconnect
    end

    # --- fetch (WebMock only) ---------------------------------------------------

    def zip_body = @zip_body ||= File.binread(File.join(FIXTURES, ADAPTER::ZIP_NAME))

    def stub_zip
      stub_request(:get, ADAPTER::ZIP_URL)
        .to_return(status: 200, body: zip_body, headers: { "Last-Modified" => "Sat, 31 Oct 2026 16:38:00 GMT" })
    end

    def test_fetch_stores_the_zip_verbatim_md5_verified
      stub_zip
      Dir.mktmpdir do |workdir|
        report = ADAPTER.new(pin: Digest::MD5.hexdigest(zip_body)).fetch(workdir)
        assert_match(/md5 pin verified/, report.notes)
        assert_equal zip_body, File.binread(File.join(workdir, ADAPTER::ZIP_NAME))
        assert_equal 3, ADAPTER.new.discover(workdir).count
      end
    end

    def test_an_md5_mismatch_aborts_before_the_tree_mutates
      stub_zip
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { ADAPTER.new(pin: "0" * 32).fetch(workdir) }
        assert_match(/misses the record's published md5/, error.message)
        refute File.exist?(File.join(workdir, ADAPTER::ZIP_NAME))
      end
    end

    def test_fetch_wraps_http_failure_in_fetch_error
      stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 500)
      Dir.mktmpdir do |workdir|
        assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) }
      end
    end
  end
end
