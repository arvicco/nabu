# frozen_string_literal: true

require "test_helper"
require "support/gloss_corpus"

module MCP
  # The lanes of nabu_search that search the SHAPE of the text, each the
  # command line's flag of the same name over the same query class:
  # `sign` (Query::Search#run_sign — a cuneiform sign's reading values),
  # `charset` (Query::Graded), `signset` (Query::SignGraded), the Han
  # structure filters `radical`/`strokes`/`char_component`
  # (Query::CharSearch over the Unihan, BabelStone IDS and KRADFILE
  # fixtures) and `gloss_lines` (Query::GlossLineSearch over the real
  # gloss corpus fixtures). Every hit carries urn, language,
  # license_class and source.
  class ToolsSearchShapesTest < Minitest::Test
    include StoreTestDB

    SIGN_LIST = Nabu::SignList.load(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"))

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(slug: "texts", name: "Texts", adapter_class: "T", license_class: "open")
      @private = Nabu::Store::Source.create(slug: "private", name: "Private", adapter_class: "T",
                                            license_class: "research_private")
      # The sign-coverage index covers the ATF corpora (Indexer::SIGN_SOURCES).
      cdli = Nabu::Store::Source.create(slug: "cdli", name: "CDLI", adapter_class: "T", license_class: "open")
      passage(cdli, "urn:sux:a", "lugal ag dumu", "sux")
      passage(cdli, "urn:sux:b", "e₂ aka gal", "sux")
      passage(cdli, "urn:sux:c", "nu banda", "sux")
      passage(cdli, "urn:sux:d", "ses ak", "sux")
      passage(@private, "urn:sux:p", "ag ag", "sux")
      passage(@open, "urn:lzh:1", "子曰學而", "lzh")
      passage(@open, "urn:lzh:2", "子曰", "lzh")
      passage(@open, "urn:lzh:3", "子曰不亦說乎", "lzh")
      passage(@open, "urn:lzh:qi", "棄而違之。", "lzh")
      passage(@open, "urn:lzh:tian", "天下一人。", "lzh")
      %w[unihan babelstone-ids kradfile].each { |slug| load_dictionary(slug) }
      Nabu::TestSupport.load_gloss_corpus(@catalog)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, sign_list: SIGN_LIST)
      Nabu::Store::GlossLineIndex.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, sign_list: SIGN_LIST)
    end

    def teardown
      @fulltext.disconnect
    end

    ADAPTERS = { "unihan" => "Unihan", "babelstone-ids" => "BabelstoneIds", "kradfile" => "Kradfile" }.freeze

    def load_dictionary(slug)
      adapter = Nabu::Adapters.const_get(ADAPTERS.fetch(slug))
      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: adapter.name, license_class: "open")
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: source)
                                   .load_from(adapter.new, workdir: Nabu::TestSupport.fixtures(slug))
    end

    def passage(source, urn, text, language)
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                              content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::Passage.create(document_id: document.id, urn: "#{urn}:1", sequence: 0, language: language,
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
                                  content_sha_raw: "x", revision: 1, withdrawn: false)
    end

    def call(args)
      result = @tools.call("nabu_search", args)
      refute result[:isError], result.dig(:content, 0, :text)
      text = result.dig(:content, 0, :text)
      text.start_with?("{") ? JSON.parse(text) : text
    end

    def urns(page) = page["matches"].map { |hit| hit["urn"] }.sort

    def test_sign_searches_every_reading_value_of_the_sign
      page = call({ "sign" => "AK", "lang" => "sux" })

      assert_equal "AK", page.dig("sign", "name")
      assert_includes page.dig("sign", "values"), "aka"
      assert_equal %w[urn:sux:a:1 urn:sux:b:1 urn:sux:d:1], urns(page), "the private passage is held out"
      assert_equal "open", page["matches"].first["license_class"]
      assert_equal "cdli", page["matches"].first["source"]
      assert_equal "nabu search --lang sux --sign AK --limit 10", page["command"]
      assert_includes urns(call({ "sign" => "AK", "lang" => "sux", "include_restricted" => true })), "urn:sux:p:1"
    end

    def test_charset_reads_inside_a_character_set
      page = call({ "charset" => "子曰學而天" })

      assert_equal %w[urn:lzh:1:1 urn:lzh:2:1], urns(page)
      strangers = call({ "charset" => "子曰", "max_foreign" => 2 })["matches"].find do |hit|
        hit["urn"] == "urn:lzh:1:1"
      end

      assert_equal 2, strangers["strangers"].size
      assert_equal "lzh", strangers["language"]
    end

    def test_signset_reads_inside_a_sign_set
      page = call({ "signset" => "ŠEŠ, AK" })

      assert_includes urns(page), "urn:sux:d:1"
      refute_includes urns(page), "urn:sux:c:1"
      assert_equal "nabu search --signset 'ŠEŠ, AK' --limit 10", page["command"]
    end

    def test_the_han_structure_filters
      page = call({ "radical" => 75 })

      assert_equal ["urn:lzh:qi:1"], urns(page)
      assert_includes page["matches"].first["matched"], "棄"
      assert_match(/radical 75/, page["note"])
      assert_equal "nabu search --radical 75 --limit 10", page["command"]
    end

    def test_gloss_lines_search_the_token_glosses
      page = call({ "query" => "king", "gloss_lines" => true, "limit" => 50 })

      assert_includes urns(page), "urn:nabu:achemenet:p261571:1"
      hit = page["matches"].find { |row| row["urn"] == "urn:nabu:achemenet:p261571:1" }

      assert(hit["words"].any? { |word| word["gloss"] == "king" })
      assert_equal "achemenet", hit["source"]
      assert_equal "nabu search king --gloss-lines --limit 50", page["command"]
    end

    def test_each_lane_composes_only_with_its_own_arguments
      [{ "sign" => "AK", "query" => "lugal" }, { "sign" => "AK", "fuzzy" => true },
       { "charset" => "子曰", "lemma" => "x" }, { "signset" => "AK", "query" => "x" },
       { "radical" => 75, "near" => "x" }, { "gloss_lines" => true }, { "query" => "x", "max_foreign" => 2 },
       { "strokes" => "eight" }, { "sign" => "qwxzzy" }].each do |args|
        assert_raises(Nabu::MCP::Tools::InvalidArguments, args.inspect) { @tools.call("nabu_search", args) }
      end
    end
  end
end
