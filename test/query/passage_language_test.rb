# frozen_string_literal: true

require "test_helper"
require "json"

module Query
  # A passage in another language than its document (the hyangga: Old
  # Korean songs inside Literary Chinese books) is found by a reader who
  # asks for its own language: the search filter reads the passage's own
  # language (the index's language column), and the language card and the
  # held-languages listing name the documents that hold such passages,
  # with the songs each reader recorded.
  class PassageLanguageTest < Minitest::Test
    include StoreTestDB

    SONGS = { "inner_parts" => { "oko" => { "kind" => "song", "names" => %w[禮敬諸佛歌 稱讃如來歌] } } }.freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      kabc = source("kabc-bj")
      cbeta = source("cbeta")
      gyunyeo = document(kabc, "urn:nabu:kabc-bj:H0060", "大華嚴首座圓通兩重大師均如傳 幷序", SONGS)
      passage(gyunyeo, "urn:nabu:kabc-bj:H0060:009T", "第七歌行化世分者 師之外學 尤閑於詞腦", "lzh", 0)
      passage(gyunyeo, "urn:nabu:kabc-bj:H0060:010T", "心未筆留 慕呂白乎隱佛體前衣 拜內乎隱身萬隱", "oko", 1)
      passage(gyunyeo, "urn:nabu:kabc-bj:H0060:011T", "今日部伊冬衣 南無佛也白孫舌良衣", "oko", 2)
      yusa = document(cbeta, "urn:nabu:cbeta:T49n2039", "三國遺事", {})
      passage(yusa, "urn:nabu:cbeta:T49n2039:0976c08", "其家見寢有二人。乃唱歌作舞而退。歌曰。", "lzh", 0)
      passage(yusa, "urn:nabu:cbeta:T49n2039:0976c09", "東京明期月良夜入伊遊行如可入良沙", "oko", 1)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: %w[kabc-bj cbeta])
      Nabu::Store::SourceStats.derive!(@catalog, note: "test seed")
    end

    def teardown
      @fulltext.disconnect
    end

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(source, urn, title, metadata)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: "lzh",
                                   content_sha256: "x", revision: 1, withdrawn: false,
                                   metadata_json: JSON.generate(metadata))
    end

    def passage(doc, urn, text, language, sequence)
      Nabu::Store::Passage.create(document_id: doc.id, urn: urn, sequence: sequence, language: language, text: text,
                                  text_normalized: Nabu::Normalize.search_form(text, language: language),
                                  content_sha_raw: "x", revision: 1, withdrawn: false)
    end

    def search(query, **)
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).run(query, **)
    end

    def info = Nabu::Query::LanguageInfo.new(catalog: @catalog, fulltext: @fulltext)

    def test_a_song_is_found_under_its_own_language
      assert_equal %w[urn:nabu:kabc-bj:H0060:010T], search("心未筆留", lang: "oko").map(&:urn)
      assert_equal %w[urn:nabu:kabc-bj:H0060:010T], search("慕呂白乎隱", lang: "oko").map(&:urn)
      assert_equal %w[urn:nabu:cbeta:T49n2039:0976c09], search("東京明期月良", lang: "oko").map(&:urn)
    end

    def test_a_song_is_found_without_a_filter
      assert_equal %w[urn:nabu:kabc-bj:H0060:010T], search("心未筆留").map(&:urn)
    end

    # The songs are Korean, not Literary Chinese: --lang lzh means the
    # language of the text, so it keeps the prose and leaves the songs.
    def test_the_prose_stays_under_its_documents_language
      assert_equal %w[urn:nabu:kabc-bj:H0060:009T], search("師之外學", lang: "lzh").map(&:urn)
      assert_empty search("師之外學", lang: "oko")
      assert_empty search("心未筆留", lang: "lzh")
    end

    def test_the_card_names_the_documents_holding_the_songs
      rows = info.passages_inside("oko")
      assert_equal %w[urn:nabu:cbeta:T49n2039 urn:nabu:kabc-bj:H0060], rows.map(&:urn).sort
      gyunyeo = rows.find { |row| row.source == "kabc-bj" }
      assert_equal 2, gyunyeo.passages
      assert_equal "lzh", gyunyeo.language
      assert_equal "song", gyunyeo.part_kind
      assert_equal %w[禮敬諸佛歌 稱讃如來歌], gyunyeo.parts
      yusa = rows.find { |row| row.source == "cbeta" }
      assert_equal 1, yusa.passages
      assert_empty yusa.parts
    end

    def test_a_language_held_only_inside_other_documents_is_a_held_language
      oko = info.held.find { |entry| entry.code == "oko" }
      refute_nil oko, "Old Korean is held, if only inside Literary Chinese documents"
      assert_equal 0, oko.documents
      assert_equal 3, oko.passages_inside
      assert_equal 0, info.held.find { |entry| entry.code == "lzh" }.passages_inside
    end

    # The listing reaches the passages by their language index, never by
    # walking every passage of the sources concerned (on the live library
    # the join to documents and sources planned the walk: 0.5 s warm,
    # seconds cold, for 82 passages).
    # The live library's own statistics for the tables the listing reads
    # (its sqlite_stat1, 2026-12-30): with them the planner prefers the
    # walk from the source's slug, as it did live.
    LIVE_STATISTICS = {
      %w[passages passages_language_index] => "167056923 334",
      %w[passages passages_id_document_index] => "167056923 1 1",
      %w[passages passages_document_id_sequence_index] => "167056923 1 1",
      %w[passages passages_urn_index] => "167056923 1",
      %w[sources sources_slug_index] => "825 1",
      %w[documents documents_urn_index] => "4063702 1",
      %w[documents documents_source_id_index] => "4063702 501"
    }.freeze

    def live_statistics!
      @catalog.run("ANALYZE")
      @catalog.run("DELETE FROM sqlite_stat1")
      LIVE_STATISTICS.each do |(table, index), stat|
        @catalog[:sqlite_stat1].insert(tbl: table, idx: index, stat: stat)
      end
      @catalog.run("ANALYZE sqlite_schema")
    end

    def test_the_listing_reads_passages_by_their_language
      live_statistics!
      statements = []
      logger = Object.new
      logger.define_singleton_method(:info) do |message|
        return unless message.include?("SELECT")

        statements << message[/SELECT .*/m]
      end
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |_message| nil } }
      @catalog.loggers << logger
      info.passages_inside("oko")
      @catalog.loggers.delete(logger)
      reads = statements.compact.grep(/FROM `passages`/)
      refute_empty reads
      reads.each do |sql|
        plan = @catalog.fetch("EXPLAIN QUERY PLAN #{sql}").map { |row| row[:detail] }
        passages = plan.grep(/\b(SCAN|SEARCH) passages\b/)
        assert(passages.all? { |detail| detail.include?("passages_language_index") }, plan.inspect)
      end
    end

    def test_the_card_record_carries_the_listing
      languages = Nabu::Languages.new(catalog: @catalog)
      card = Nabu::Query::LanguageCard.new(languages: languages, info: info).card("oko")
      assert_equal %w[urn:nabu:cbeta:T49n2039 urn:nabu:kabc-bj:H0060], card.inside.map(&:urn).sort
      assert_equal 3, card.relevance.passages
    end
  end
end
