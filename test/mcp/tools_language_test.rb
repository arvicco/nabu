# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_language: the `nabu language CODE` card as a record, and the held
  # languages as a list — the assistant's (and the pages') language desk.
  # The catalogue holds two documents under the bare Latin code and one
  # Medieval Latin document (la-med, which the registry's codemap files
  # under lat:med), beside a Greek one; the registry is the test mirror of
  # nabu-lects (Latin's ladder: Old, Classical, Late, Medieval,
  # Renaissance and New Latin).
  class ToolsLanguageTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      texts = Nabu::Store::Source.create(slug: "texts", name: "Texts", adapter_class: "TestAdapter",
                                         license_class: "open")
      [%w[lat 1], %w[lat 2], %w[la-med 1], %w[grc 1]].each do |language, n|
        @catalog[:documents].insert(source_id: texts.id, urn: "urn:nabu:test:#{language}:#{n}", title: "T",
                                    language: language, content_sha256: "x", revision: 1, withdrawn: false)
      end
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil, lects: lects)
    end

    def call(args)
      result = @tools.call("nabu_language", args)
      refute result[:isError], result.dig(:content, 0, :text)
      text = result.dig(:content, 0, :text)
      text.start_with?("{") ? JSON.parse(text) : text
    end

    def test_the_card_names_the_language_its_descent_and_its_ladder
      card = call({ "code" => "lat" })

      assert_equal "language", card["type"]
      assert_equal "lat", card["code"]
      assert_equal "Latin", card["name"]
      assert_equal(%w[itc:pro ine], card["descent"].map { |step| step["code"] })
      assert_equal "Proto-Italic", card["descent"].first["name"]
      medieval = card["stages"].find { |stage| stage["tag"] == "med" }

      assert_equal "Medieval Latin", medieval["name"]
      assert_equal 1, medieval["documents"]
      assert_equal [600, 1350], medieval["band"]
      old = card["stages"].find { |stage| stage["tag"] == "arch" }

      assert old["circa"], "a conventional band reads as approximate"
      assert_equal 0, old["documents"], "an empty rung is listed, with its band"
      assert_equal 2, card["unstaged"]
      assert_equal "nabu language lat", card["command"]
    end

    def test_the_card_counts_what_the_library_holds
      card = call({ "code" => "lat" })

      assert_equal 2, card.dig("holdings", "documents")
      assert_equal [], card.dig("holdings", "dictionaries")
    end

    def test_an_unknown_code_is_said_in_words
      text = call({ "code" => "qqq" })

      assert_kind_of String, text
      assert_match(/nothing/, text)
    end

    def test_the_list_names_each_held_language_with_its_counts
      list = call({ "list" => true })

      assert_equal "languages", list["type"]
      latin = list["rows"].find { |row| row["code"] == "lat" }

      assert_equal "Latin", latin["name"]
      assert_equal 2, latin["documents"]
      assert_equal 0, latin["automatic_lemma_rows"], "the automatic rows ride beside the gold count"
      assert(list["rows"].any? { |row| row["code"] == "grc" })
      assert_equal "nabu language --list", list["command"]
    end

    def test_code_or_list_is_asked
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) { @tools.call("nabu_language", {}) }

      assert_match(/code/, error.message)
    end
  end
end
