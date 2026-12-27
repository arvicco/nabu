# frozen_string_literal: true

require "test_helper"
require "support/sign_search_shelves"

module MCP
  # The sign tool's searches: `as` component, sense and the five Han
  # readings by language answer the same counted list grouped by script the
  # command line prints (Query::SignSearch through the sign lookup), with
  # every dataset that answered attributed.
  class ToolsCharSearchTest < Minitest::Test
    include StoreTestDB
    include SignSearchShelves

    SIGN_LIST = Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"))
    HIEROGLYPHS = Nabu::Hieroglyphs.load(File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt"))

    def setup
      @catalog = load_sign_shelves(store_test_db)
      with_sign_canonical { |dir| Nabu::Store::SignSearch.rebuild!(catalog: @catalog, canonical_dir: dir) }
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def payload(args, catalog: @catalog)
      tools = Nabu::MCP::Tools.new(catalog: catalog, fulltext: @fulltext, sign_list: SIGN_LIST,
                                   hieroglyphs: HIEROGLYPHS, ucd: nil)
      result = tools.call("nabu_char", args)
      refute result[:isError], result.inspect
      JSON.parse(result[:content].fetch(0).fetch(:text))
    end

    def test_signs_meaning_a_word_grouped_by_script
      body = payload({ "query" => "water", "as" => "sense" })
      assert_equal "sign-search", body["kind"]
      assert_equal "sense", body["as"]
      assert_equal(%w[hieroglyph han], body["scripts"].map { |row| row["script"] })
      assert_equal 2, body["total"]
      sources = body["attribution"].map { |row| row["source"] }
      assert_includes sources, "unikemet"
      assert_includes sources, "baxter-sagart"
      assert body["license"], "the spine's licence is named"
    end

    def test_components_page_by_limit_and_offset
      body = payload({ "query" => "木", "as" => "component", "limit" => 2, "offset" => 2 })
      assert_equal 6, body["total"]
      han = body["scripts"].first
      assert_equal 2, han["hits"].size
      assert_equal "han", han["as"], "each hit opens its Han card"
    end

    def test_a_cantonese_reading
      body = payload({ "query" => "jat1", "as" => "cantonese" })
      assert_equal(["一"], body["scripts"].first["hits"].map { |hit| hit["sign"] })
    end

    def test_under_any_a_word_no_sign_carries_is_searched_by_sense
      body = payload({ "query" => "brother" })
      assert_equal "sign-search", body["kind"]
      assert_equal "sense", body["search"]
    end

    def test_an_unbuilt_index_is_said
      body = payload({ "query" => "water", "as" => "sense" }, catalog: store_test_db)
      assert_equal Nabu::Query::SignSearchLens::NOT_BUILT, body["note"]
      refute_match(/--|MCP|nabu_/, body["note"], "a reader's note carries no flag or tool name")
    end
  end
end
