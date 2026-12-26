# frozen_string_literal: true

require "test_helper"

module MCP
  # The sign tool's input classification and its Han lane: an input that is
  # no sign answers a plain miss (with the nearest sign names where any
  # exist and one line of what the tool takes); only a Han character takes
  # the Han lane, and that lane serves the same card `nabu char --json`
  # prints, from the same query code.
  class ToolsCharTest < Minitest::Test
    include StoreTestDB

    SIGN_LIST = Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"))
    HIEROGLYPHS = Nabu::Hieroglyphs.load(File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt"))

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def tools(sign_list: SIGN_LIST, hieroglyphs: HIEROGLYPHS)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, sign_list: sign_list, hieroglyphs: hieroglyphs)
    end

    def char(query, **)
      result = tools(**).call("nabu_char", { "query" => query })
      refute result[:isError], "a lookup is never a failed request"
      result[:content].fetch(0).fetch(:text)
    end

    def payload(query, **)
      JSON.parse(char(query, **))
    end

    def load_unihan
      source = Nabu::Store::Source.create(slug: "unihan", name: "Unihan", adapter_class: "Nabu::Adapters::Unihan",
                                          license: "Unicode License V3", license_class: "open")
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: source)
                                   .load_from(Nabu::Adapters::Unihan.new, workdir: Nabu::TestSupport.fixtures("unihan"))
    end

    # -- the miss -------------------------------------------------------------

    def test_a_latin_letter_that_is_no_sign_answers_a_plain_miss
      body = payload("v")
      assert_nil body["card"]
      assert_empty body["candidates"], "the frozen candidates key stays the ambiguity list"
      assert_equal 'No sign is held under "v".', body.fetch("note")
      assert_match(/cuneiform sign/, body.fetch("takes"))
      assert_match(/Han character/, body.fetch("takes"))
      refute_match(/Han/, body.fetch("note"), "the miss names no script the input is not")
      assert_equal [], body.fetch("nearest")
    end

    def test_any_non_han_single_character_takes_the_sign_name_lane
      %w[a λ ж].each do |input|
        body = payload(input)
        assert_equal "No sign is held under \"#{input}\".", body.fetch("note"), input
      end
    end

    def test_a_mistyped_cuneiform_name_answers_the_nearest_sign_names
      body = payload("MINN")
      assert_nil body["card"]
      assert_equal 'No sign is held under "MINN".', body.fetch("note")
      names = body.fetch("nearest").map { |row| row.fetch("name") }
      assert_includes names, "MIN"
      min = body.fetch("nearest").find { |row| row["name"] == "MIN" }
      assert_equal "𒈫", min.fetch("glyph")
    end

    def test_the_ascii_fold_applies_before_the_nearest_names_are_sought
      names = payload("SZESZZ").fetch("nearest").map { |row| row.fetch("name") }
      assert_includes names, "ŠEŠ"
    end

    def test_a_held_sign_name_still_answers_its_card
      assert_equal "MIN", payload("MIN").dig("card", "name")
      assert_equal "U+13143", payload("G5").dig("card", "codepoint")
      refute payload("MIN").key?("note"), "a card carries no miss note"
    end

    # -- the Han lane ----------------------------------------------------------

    def test_a_han_character_is_served_the_command_lines_card
      load_unihan
      body = payload("棄")
      expected = Nabu::Query::Char.json_payload(
        "棄", Nabu::Query::Char.new(catalog: @catalog, fulltext: @fulltext).run("棄")
      )
      assert_equal "han", body.fetch("kind")
      assert_equal expected.fetch("glyph"), body.fetch("glyph")
      assert_equal JSON.parse(JSON.generate(expected.fetch("card"))), body.fetch("card"),
                   "the tool and `nabu char --json` print one card"
      assert_includes body.dig("card", "readings_sinoxenic").map(&:first), "Mandarin"
      assert_includes body.dig("card", "held_shelves"), "unihan"
    end

    def test_the_han_card_names_its_dictionaries_and_their_licences
      load_unihan
      body = payload("棄")
      assert_equal %w[unihan open], body.values_at("source", "license_class")
      assert_equal(["unihan"], body.fetch("attribution").map { |row| row.fetch("source") })
    end

    def test_a_han_character_without_the_han_dictionaries_says_how_to_add_them
      text = char("水")
      assert_match(/nabu sync unihan/, text)
      refute_match(/\bP\d+(?:-\d+)?\b|MCP|contract|nabu_/, text)
    end

    def test_several_han_characters_are_no_single_card
      body = payload("水火")
      assert_equal 'No sign is held under "水火".', body.fetch("note")
    end
  end
end
