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

    UCD = Nabu::Ucd.load(File.join(Nabu::TestSupport.fixtures("ucd"), "UnicodeData.txt"))

    def tools(sign_list: SIGN_LIST, hieroglyphs: HIEROGLYPHS, ucd: nil)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, sign_list: sign_list, hieroglyphs: hieroglyphs,
                           ucd: ucd)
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

    # -- the qualifiers and the grouped answer (Query::SignLookup) -------------

    KIN_LIST = Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"), "kin-excerpt.asl"))

    def ask(args, **)
      result = tools(**).call("nabu_char", args)
      refute result[:isError], result[:content].inspect
      JSON.parse(result[:content].fetch(0).fetch(:text))
    end

    def test_any_answers_every_lens_grouped_with_the_first_lens_keys_unchanged
      load_unihan
      body = ask({ "query" => "qi" }, sign_list: KIN_LIST)
      assert_equal "KIN", body.dig("card", "name"), "the single-card keys keep their shape"
      assert_equal "osl", body.fetch("source")
      groups = body.fetch("groups")
      assert_equal(%w[cuneiform-value han-reading], groups.map { |g| g["as"] })
      assert_equal(["cuneiform value: KIN", "Han reading: 1 Han character read qi"],
                   groups.map { |g| "#{g['label']}: #{g['summary']}" })
      reading = groups.last.fetch("answer")
      assert_equal "han-reading", reading.fetch("kind")
      assert_equal(["棄"], reading.fetch("matches").map { |m| m["glyph"] })
      assert_equal "unihan", reading.fetch("source"), "each answer carries its own licence envelope"
      assert_equal "osl", groups.first.dig("answer", "source")
    end

    def test_the_qualifier_narrows_to_one_lens
      load_unihan
      reading = ask({ "query" => "qi", "as" => "han-reading" }, sign_list: KIN_LIST)
      assert_equal "han-reading", reading.fetch("as")
      assert_equal(["棄"], reading.fetch("matches").map { |m| m["glyph"] })
      refute reading.key?("card")
      refute reading.key?("groups")
      value = ask({ "query" => "qi", "as" => "cuneiform-value" }, sign_list: KIN_LIST)
      assert_equal "KIN", value.dig("card", "name")
      refute value.key?("groups")
    end

    def test_a_reading_list_pages_and_filters_by_tone
      load_unihan
      page = ask({ "query" => "ya", "as" => "han-reading", "limit" => 1, "offset" => 1 })
      assert_equal 3, page.fetch("total")
      assert_equal 1, page.fetch("matches").size
      assert_equal({ "4" => 3 }, page.fetch("tones"))
      toned = ask({ "query" => "ya", "as" => "han-reading", "tone" => 4 })
      assert_equal 3, toned.fetch("total")
      none = ask({ "query" => "ya", "as" => "han-reading", "tone" => 1 })
      assert_equal 'No sign is held under "ya".', none.fetch("note")
      assert_equal "han-reading", none.fetch("as")
    end

    def test_an_unknown_qualifier_is_a_request_to_fix
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        tools.call("nabu_char", { "query" => "qi", "as" => "klingon" })
      end
      assert_match(/han-reading/, error.message)
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        tools.call("nabu_char", { "query" => "qi", "tone" => 7 })
      end
    end

    def test_a_reading_alone_answers_the_reading_list
      load_unihan
      body = ask({ "query" => "qi" })
      assert_equal "han-reading", body.fetch("kind"), "without a cuneiform answer the reading list is the answer"
      refute body.key?("groups")
    end

    def test_several_han_characters_are_no_single_card
      body = payload("水火")
      assert_equal 'No sign is held under "水火".', body.fetch("note")
    end

    # -- the generic card from the Unicode Character Database -----------------

    def test_a_letter_of_any_other_script_is_served_the_unicode_card
      body = payload("𐤀", ucd: UCD)
      assert_equal "unicode", body.fetch("kind")
      assert_nil body["card"], "card stays the rich systems' key"
      assert_equal "PHOENICIAN LETTER ALF", body.dig("unicode", "identity", "name")
      assert_equal "Phoenician", body.dig("unicode", "identity", "script")
      assert_equal "right to left", body.dig("unicode", "bidi", "label")
      assert_equal %w[ucd open], body.values_at("source", "license_class")
      assert_equal "character database", body.fetch("attribution").first.fetch("role")
      refute body.key?("note"), "a card carries no miss note"
    end

    def test_the_unicode_card_is_the_command_lines_lens
      body = payload("ა", ucd: UCD)
      expected = Nabu::Query::UnicodeCard.json_payload(
        Nabu::Query::UnicodeCard.new(ucd: UCD, fulltext: @fulltext).run("ა")
      )
      assert_equal JSON.parse(JSON.generate(expected.fetch("unicode"))), body.fetch("unicode")
      assert_equal(%w[U+1C90 U+10A0 U+2D00], body.dig("unicode", "related").map { |row| row.fetch("codepoint") })
    end

    def test_a_code_point_and_a_unicode_name_reach_the_card
      assert_equal "U+10900", payload("U+10900", ucd: UCD).dig("unicode", "identity", "codepoint")
      assert_equal "U+16A0", payload("fehu", ucd: UCD).dig("unicode", "identity", "codepoint")
    end

    def test_a_name_shared_by_several_signs_lists_them
      body = payload("georgian an", ucd: UCD)
      assert_equal 4, body.fetch("total")
      assert_equal "GEORGIAN CAPITAL LETTER AN", body.fetch("matches").first.fetch("name")
    end

    def test_a_single_latin_letter_is_a_plain_miss_that_offers_the_unicode_choice
      text = char("v", ucd: UCD)
      body = JSON.parse(text)
      assert_nil body["unicode"], "no Unicode card under the default reading"
      assert_equal 'No sign is held under "v".', body.fetch("note")
      assert_match(/Latin letter v/, body.fetch("hint"))
      assert_match(/Unicode code point or name/, body.fetch("hint"), "the page's own label for the choice")
      ["Han reading", "Han character card", "CLI-only", "nabu_define", "nabu_char", "MCP", "contract"].each do |word|
        refute_includes text, word
      end
      named = tools(ucd: UCD).call("nabu_char", { "query" => "a", "as" => "unicode-name" })
      assert_equal "U+0061", JSON.parse(named[:content].fetch(0).fetch(:text)).dig("unicode", "identity", "codepoint")
    end

    def test_a_mistyped_unicode_name_misses_with_the_nearest_unicode_names
      body = payload("PHOENICIAN LETTER ALEF", ucd: UCD)
      assert_equal 'No sign is held under "PHOENICIAN LETTER ALEF".', body.fetch("note")
      nearest = body.fetch("nearest").first
      assert_equal ["PHOENICIAN LETTER ALF", "𐤀"], nearest.values_at("name", "glyph")
    end

    def test_a_cuneiform_name_still_wins_over_a_unicode_word
      assert_equal "MIN", payload("MIN", ucd: UCD).dig("card", "name")
    end
  end
end
