# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# More on every sign's card from data already held: the Han dictionary keys
# (Unihan's dictionary positions, structure keys and Cantonese readings) on
# the Han card and as ways in, and the fields a sign's Unicode name gives on
# the Unicode card. One code path: the sign tool and `nabu char` serve the
# same records (the sign screen draws the tool's).
module Query
  class SignCardFieldsTest < Minitest::Test
    include StoreTestDB

    UCD = Nabu::Ucd.load(File.join(Nabu::TestSupport.fixtures("ucd"), "UnicodeData.txt"))

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def load_unihan(catalog = @catalog)
      source = Nabu::Store::Source.create(slug: "unihan", name: "Unihan", adapter_class: "Nabu::Adapters::Unihan",
                                          license: "Unicode License V3", license_class: "open")
      Nabu::Store::DictionaryLoader.new(db: catalog, source: source)
                                   .load_from(Nabu::Adapters::Unihan.new, workdir: Nabu::TestSupport.fixtures("unihan"))
      Dir.mktmpdir do |dir|
        FileUtils.cp_r(Nabu::TestSupport.fixtures("unihan"), File.join(dir, "unihan"))
        Nabu::Store::HanKeys.rebuild!(catalog: catalog, canonical_dir: dir)
      end
    end

    def tool(query, as: nil)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, ucd: UCD)
      args = { "query" => query }
      args["as"] = as if as
      result = tools.call("nabu_char", args)
      refute result[:isError]
      JSON.parse(result[:content].fetch(0).fetch(:text))
    end

    # -- the Han card ---------------------------------------------------------

    def test_the_han_card_carries_the_dictionary_keys
      load_unihan
      keys = tool("棄").dig("card", "unihan_keys")
      by_field = keys.to_h { |key| [key["field"], key["values"]] }
      assert_equal ["14913"], by_field["kMorohashi"]
      assert_equal ["0535a"], by_field["kGSR"]
      assert_equal ["353.14"], by_field["kSBGY"]
      assert_equal ["0531.150"], by_field["kKangXi"]
      assert_equal ["21237.070"], by_field["kHanYu"]
      assert_equal ["YITD"], by_field["kCangjie"]
      assert_equal ["hei3"], by_field["kCantonese"]
      assert_equal "Morohashi, Dai Kan-Wa jiten", keys.find { |key| key["field"] == "kMorohashi" }["label"]
    end

    def test_a_dictionary_number_opens_the_han_card
      load_unihan
      payload = tool("Morohashi 14913")
      assert_equal "han", payload["kind"]
      assert_equal "棄", payload["glyph"]
      assert_equal "kMorohashi", payload.dig("key", "field")
      assert_equal "unihan", payload["source"], "the Han card keeps its licence envelope"
      assert_equal "han", tool("GSR 535a", as: "han-index")["kind"]
    end

    def test_a_key_several_characters_share_answers_as_a_list
      load_unihan
      payload = tool("Cangjie GN")
      assert_equal "han-index", payload["kind"]
      assert_equal 2, payload["total"]
      assert_equal(%w[㐊 㐋], payload["matches"].map { |match| match["glyph"] })
    end

    def test_the_command_line_prints_the_same_keys
      Dir.mktmpdir do |root|
        config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                  sources_path: File.join(root, "sources.yml"), config_path: "(test)")
        FileUtils.mkdir_p(config.db_dir)
        db = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.migrate!(db)
        Nabu::Store.setup!(db)
        load_unihan(db)
        db.disconnect
        out = with_config(config) { cli(%w[char 棄]) }
        assert_match(/^dictionary keys \(Unihan\):$/, out)
        assert_match(/^  Morohashi, Dai Kan-Wa jiten +14913$/, out)
        assert_match(/^  Cantonese \(Jyutping\) +hei3$/, out)
        json = JSON.parse(with_config(config) { cli(["char", "Morohashi 14913", "--json"]) })
        assert_equal "棄", json["glyph"]
        listed = with_config(config) { cli(["char", "Cangjie GN"]) }
        assert_match(/^Cangjie code GN: 2 Han characters$/, listed)
        assert_match(/^  㐊  U\+340A  GN$/, listed)
      end
    end

    # -- the Unicode card -----------------------------------------------------

    def test_the_unicode_card_carries_the_fields_its_name_gives
      fields = tool("ᚠ").dig("unicode", "name_fields")
      assert_equal([["rune names", "fehu · feoh · fe", "Unicode character name"],
                    ["sound value", "f", "Unicode character name"]],
                   fields.map { |field| field.values_at("label", "value", "source") })
      linear_b = tool("𐀀").dig("unicode", "name_fields").to_h { |field| [field["label"], field["value"]] }
      assert_equal({ "Bennett number" => "B008", "sign class" => "syllabogram", "sound value" => "a" }, linear_b)
      phoenician = tool("𐤀").dig("unicode", "name_fields")
      assert_equal({ "label" => "letter name", "value" => "alf", "source" => "Unicode character name" },
                   phoenician.first)
      by_label = phoenician.to_h { |field| [field["label"], field["value"]] }
      assert_equal "ʾ", by_label["sound value"]
      assert_equal "1 of 22", by_label["position in the alphabet"]
      assert_match(/Friedrich & Röllig/, phoenician.last["source"], "the value table names its handbook")
    end

    # A dictionary named as the qualifier takes the bare number.
    def test_one_dictionary_as_the_qualifier_takes_the_bare_number
      load_unihan
      assert_equal "棄", tool("0535a", as: "karlgren")["glyph"]
      assert_equal "棄", tool("14913", as: "morohashi")["glyph"]
      assert_equal "棄", tool("0531.150", as: "kangxi")["glyph"]
      assert_equal "棄", tool("535a", as: "gsr")["glyph"], "gsr is the same choice as karlgren"
      assert_equal(%w[㐊 㐋], tool("84.071", as: "kangxi")["matches"].map { |match| match["glyph"] })
    end

    # A Bennett number (or a GORILA or Cypro-Minoan one) opens the sign's
    # Unicode card, whose fields give its value.
    def test_a_sign_list_number_opens_the_unicode_card
      payload = tool("B008")
      assert_equal "unicode", payload["kind"]
      assert_equal "𐀀", payload.dig("unicode", "identity", "glyph")
      assert_equal "𐀀", tool("b8").dig("unicode", "identity", "glyph")
      fields = payload.dig("unicode", "name_fields").to_h { |field| [field["label"], field["value"]] }
      assert_equal "a", fields["sound value"]
    end

    def test_the_command_line_answers_a_bennett_number_with_the_value
      out, = capture_io do
        group = Nabu::Query::SignLookup.new(Nabu::Query::SignLookup::Sources.new(ucd: UCD)).run("B008").groups.first
        assert_equal "Bennett number B008", group.label
        Nabu::Query::UnicodeLens.text_lines(group).each { |line| puts line }
      end
      assert_match(/^sound value: a \(Unicode character name\)$/, out)
    end

    def test_the_unicode_card_lines_name_the_source
      group = Nabu::Query::SignLookup.new(Nabu::Query::SignLookup::Sources.new(ucd: UCD)).run("ᚠ").groups.first
      lines = Nabu::Query::UnicodeLens.text_lines(group)
      assert_includes lines, "rune names: fehu · feoh · fe (Unicode character name)"
      assert_includes lines, "sound value: f (Unicode character name)"
    end

    private

    def with_config(config)
      original = Nabu::Config.method(:load)
      Nabu::Config.define_singleton_method(:load) { |*, **| config }
      yield
    ensure
      Nabu::Config.define_singleton_method(:load, original)
    end

    def cli(argv)
      out, = capture_io do
        Nabu::CLI.start(argv)
      rescue SystemExit
        nil
      end
      out
    end
  end
end
