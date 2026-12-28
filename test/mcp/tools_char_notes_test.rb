# frozen_string_literal: true

require "test_helper"

module MCP
  # The sign tool serves the generic card's notes exactly as the command
  # line's lens builds them — the Translingual Wiktionary entry and the
  # held texts about the script — and names the Translingual shelf among
  # the card's sources when its entry is on the card.
  class ToolsCharNotesTest < Minitest::Test
    include StoreTestDB

    UCD = Nabu::Ucd.load(File.join(Nabu::TestSupport.fixtures("ucd"), "UnicodeData.txt"))

    def setup
      @catalog = class_template_db do |db|
        source = Nabu::Store::Source.create(slug: "wiktionary-mul", name: "wiktionary-mul",
                                            adapter_class: Nabu::Adapters::WiktionaryMul.name,
                                            license_class: "attribution",
                                            license: Nabu::Adapters::WiktionaryMul.manifest.license)
        Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                     .load_from(Nabu::Adapters::WiktionaryMul.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-mul"))
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def payload(query)
      result = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, ucd: UCD)
                               .call("nabu_char", { "query" => query })
      refute result[:isError]
      JSON.parse(result[:content].fetch(0).fetch(:text))
    end

    def test_the_rune_card_carries_the_translingual_entry_and_names_its_shelf
      body = payload("ᚠ")
      entry = body.dig("unicode", "translingual", 0)
      assert_equal ["*fehu (“cattle”)"], entry.fetch("names")
      assert_match(/Etruscan 𐌅/, entry.fetch("descent"))
      shelf = body.fetch("attribution").find { |row| row["source"] == "wiktionary-mul" }
      refute_nil shelf, "the Translingual shelf is named among the card's sources"
      assert_equal "attribution", shelf.fetch("license_class")
      assert_equal "letter names, values and descent", shelf.fetch("role")
    end

    def test_the_tool_serves_the_command_lines_notes
      expected = Nabu::Query::UnicodeCard.json_payload(
        Nabu::Query::UnicodeCard.new(ucd: UCD, fulltext: @fulltext, catalog: @catalog).run("ᚠ")
      )
      assert_equal JSON.parse(JSON.generate(expected.dig("unicode", "translingual"))),
                   payload("ᚠ").dig("unicode", "translingual")
    end

    def test_a_card_without_an_entry_names_no_shelf
      body = payload("𐤀")
      assert_empty body.dig("unicode", "translingual")
      refute(body.fetch("attribution").any? { |row| row["source"] == "wiktionary-mul" })
    end
  end
end
