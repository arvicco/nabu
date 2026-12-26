# frozen_string_literal: true

require "test_helper"

module Query
  # A stage in the language filter (Nabu::Query::LanguageStage): honoured
  # by the text readers as the lect filter's own rule over the language's
  # passages, refused in a sentence everywhere else, never read as the bare
  # code in silence.
  class LanguageStageTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      @source = Nabu::Store::Source.create(slug: "chronica", name: "Chronica", adapter_class: "TestAdapter",
                                           license_class: "open")
    end

    def teardown
      @fulltext.disconnect
    end

    def document(urn, stage: nil, language: "lat")
      doc = Nabu::Store::Document.create(source_id: @source.id, urn: urn, title: urn, language: language,
                                         content_sha256: "x", revision: 1, withdrawn: false)
      @catalog[:document_facets].insert(document_id: doc.id, facet: "lect", value: stage) if stage
      doc
    end

    def passage(doc, suffix, text, language: "lat")
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{doc.urn}:#{suffix}", sequence: suffix.to_i, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: "{}", content_sha_raw: "x", revision: 1
      )
    end

    def corpus
      medieval = document("urn:t:med", stage: "lat:med")
      passage(medieval, "1", "urbem igne concremavit")
      passage(medieval, "2", "concremavit graece", language: "grc")
      passage(document("urn:t:late", stage: "lat:late"), "1", "templum concremauit")
      passage(document("urn:t:cla"), "1", "castra concremauit")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def search
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, lects: @lects)
    end

    def test_a_staged_value_is_told_from_a_bare_code_and_a_script_claim
      assert Nabu::Query::LanguageStage.staged?("lat:med")
      assert Nabu::Query::LanguageStage.staged?("zho/lit")
      assert Nabu::Query::LanguageStage.staged?("grc,lat:med"), "a list with a stage in it"
      refute Nabu::Query::LanguageStage.staged?("lat")
      refute Nabu::Query::LanguageStage.staged?("san~latn"), "a script claim is a spelling of the language"
      refute Nabu::Query::LanguageStage.staged?("san-Latn")
      refute Nabu::Query::LanguageStage.staged?(nil)
    end

    def test_the_refusal_names_the_language_alone_and_where_the_stage_is_taken
      message = Nabu::Query::LanguageStage.refusal("lat:med")
      assert_match(/"lat:med" names a stage/, message)
      assert_match(/give "lat"/, message)
      assert_match(/search or a concordance takes the stage/, message)
      refute_match(/--/, message, "no command-line flag in a sentence a reader sees")
    end

    def test_search_honours_a_stage_in_the_language_filter
      corpus
      assert_equal %w[urn:t:med:1], search.run("concremavit", lang: "lat:med").map(&:urn)
      assert_equal 3, search.run("concremavit", lang: "lat").size, "the bare code keeps every period"
      runner = search
      runner.run("concremavit", lang: "lat:med")
      assert_equal "Medieval Latin", runner.language_stage.name
    end

    def test_the_count_and_the_scan_honour_the_stage_too
      corpus
      assert_equal 1, search.count("concremavit", lang: "lat:med")
      assert_equal %w[urn:t:med:1], search.run_scan("concremavit", lang: "lat:med").map(&:urn)
    end

    # The lect filter itself was dropped by the filter-free count once the
    # lect facet was materialized: the count now takes it.
    def test_the_count_takes_the_lect_filter
      corpus
      assert_equal 2, search.count("concremavit", lect: "lat:med"), "both passages of the medieval document"
      assert_equal 1, search.count("concremavit", lang: "lat", lect: "lat:med")
    end

    def test_the_lemma_and_proximity_lanes_take_the_stage
      corpus
      lemma = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext, lects: @lects)
      assert_empty lemma.run("concremo", lang: "lat:med")
      assert_equal "lat:med", lemma.language_stage.lect
      near = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext, lects: @lects)
      assert_equal %w[urn:t:med:1], near.run(query: "igne", near: "concremavit", lang: "lat:med").map(&:urn)
    end

    # A staged count over more matches than the ceiling checks the first
    # ones in corpus order and says it is a floor, never hangs.
    def test_a_staged_count_past_the_ceiling_is_a_floor_said_so
      corpus
      runner = search
      old = Nabu::Query::Search::STAGE_COUNT_CEILING
      Nabu::Query::Search.send(:remove_const, :STAGE_COUNT_CEILING)
      Nabu::Query::Search.const_set(:STAGE_COUNT_CEILING, 1)
      assert_equal 1, runner.count("concremavit", lang: "lat:med")
      assert runner.count_bounded
      assert_match(/the count is a floor: .* first 1 of the language's 3 matches were checked/, runner.count_note)
    ensure
      Nabu::Query::Search.send(:remove_const, :STAGE_COUNT_CEILING)
      Nabu::Query::Search.const_set(:STAGE_COUNT_CEILING, old)
    end

    def test_a_staged_count_within_the_ceiling_is_exact
      corpus
      runner = search
      assert_equal 1, runner.count("concremavit", lang: "lat:med")
      refute runner.count_bounded
    end

    def test_the_narrowing_language_covers_every_code_the_stage_holds
      stage = Nabu::Query::LanguageStage.resolve("lat:med", lects: @lects, catalog: @catalog)
      assert_equal "lat", stage.lang
      assert_equal "Medieval Latin", stage.name
    end

    # Literary Chinese is held as lzh, which the code map sends to zho/lit
    # (a claim, not a spelling of zho): lzh narrows. With Mandarin held too
    # (cmn, a spelling of zho and so a possible ruling into the stage) no
    # one code covers both and the stage filter alone decides.
    def test_the_narrowing_language_is_the_held_code_or_none
      held = ->(code) { @catalog[:source_stats_languages].insert(source_id: @source.id, language: code) }
      held.call("lzh")
      assert_equal "lzh", Nabu::Query::LanguageStage.resolve("zho/lit", lects: @lects, catalog: @catalog).lang
      held.call("och")
      assert_equal "lzh", Nabu::Query::LanguageStage.resolve("zho/lit", lects: @lects, catalog: @catalog).lang,
                   "Old Chinese is another stage, never under Literary Chinese"
      held.call("cmn")
      assert_nil Nabu::Query::LanguageStage.resolve("zho/lit", lects: @lects, catalog: @catalog).lang
    end
  end
end
