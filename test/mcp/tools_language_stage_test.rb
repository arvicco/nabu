# frozen_string_literal: true

require "test_helper"

module MCP
  # A stage in a tool's `lang` (lat:med): nabu_search and nabu_concord
  # filter by it (Query::LanguageStage); every other tool with a `lang`
  # refuses it in a sentence — one test per tool, so a new tool cannot
  # slip past. The concordance's record also marks a keyword it could not
  # locate and counts the matches the restricted classes leave out.
  class ToolsLanguageStageTest < Minitest::Test
    include StoreTestDB

    STAGE = "lat:med"

    LANG_TOOLS = Nabu::MCP::Tools::TOOLS.select do |_name, tool|
      tool.fetch(:input_schema).fetch(:properties, {}).key?(:lang)
    end.keys.freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    end

    def teardown
      @fulltext&.disconnect
    end

    def tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: @lects)

    def payload(result) = JSON.parse(result[:content].fetch(0).fetch(:text))

    def test_the_census_of_lang_tools_holds_the_readers
      assert_includes LANG_TOOLS, "nabu_search"
      assert_includes LANG_TOOLS, "nabu_concord"
      assert_operator LANG_TOOLS.size, :>=, 5
    end

    (LANG_TOOLS - Nabu::MCP::Tools::STAGE_TOOLS).each do |name|
      define_method("test_#{name}_refuses_a_stage_in_lang") do
        error = assert_raises(Nabu::MCP::Tools::InvalidArguments) { tools.call(name, { "lang" => STAGE }) }
        assert_match(/the language "lat:med" names a stage/, error.message)
        assert_match(/give "lat"/, error.message)
        refute_match(/--/, error.message)
      end
    end

    %w[similar_to sense translations annotations fuzzy gloss].each do |lane|
      define_method("test_the_#{lane}_lane_of_search_refuses_a_stage") do
        args = { "similar_to" => { "similar_to" => "urn:x" }, "sense" => { "sense" => 1 },
                 "translations" => { "translations" => true, "query" => "x" },
                 "annotations" => { "annotations" => true, "query" => "x" },
                 "fuzzy" => { "fuzzy" => true, "query" => "xyz" }, "gloss" => { "gloss" => "fire" } }.fetch(lane)
        error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
          tools.call("nabu_search", args.merge("lang" => STAGE))
        end
        assert_match(/names a stage.*\(#{lane} reads the language alone\)/, error.message)
      end
    end

    # -- the honouring tools --------------------------------------------------

    def seed
      source = Nabu::Store::Source.create(slug: "chronica", name: "Chronica", adapter_class: "TestAdapter",
                                          license_class: "open")
      closed = Nabu::Store::Source.create(slug: "closed", name: "Closed", adapter_class: "TestAdapter",
                                          license_class: "restricted")
      [["urn:t:med", source, "lat:med", "urbem igne concremavit"],
       ["urn:t:late", source, "lat:late", "templum concremauit"],
       ["urn:t:cla", source, nil, "castra concremauit"],
       ["urn:t:held", closed, "lat:med", "domum concremavit"]].each do |urn, owner, stage, text|
        doc = Nabu::Store::Document.create(source_id: owner.id, urn: urn, title: urn, language: "lat",
                                           content_sha256: "x", revision: 1, withdrawn: false)
        @catalog[:document_facets].insert(document_id: doc.id, facet: "lect", value: stage) if stage
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1", sequence: 0, language: "lat", text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def test_concord_filters_by_the_stage_and_names_it
      seed
      data = payload(tools.call("nabu_concord", { "query" => "'concremavit'", "lang" => STAGE }))
      assert_equal(["urn:t:med:1"], data.fetch("rows").map { |row| row.fetch("urn") })
      assert_equal "concremavit", data.fetch("rows").first.fetch("keyword")
      assert_equal({ "lect" => "lat:med", "name" => "Medieval Latin" }, data.fetch("stage"))
      assert_equal 1, data.fetch("withheld")
      assert_match(/1 more match is not shown here: it lies in texts whose licence/, data.fetch("withheld_note"))
    end

    def test_search_and_its_count_filter_by_the_stage
      seed
      hits = payload(tools.call("nabu_search", { "query" => "concremavit", "lang" => STAGE })).fetch("matches")
      assert_equal(["urn:t:med:1"], hits.map { |hit| hit.fetch("urn") })
      counted = payload(tools.call("nabu_search", { "query" => "concremavit", "lang" => STAGE, "count" => true }))
      assert_equal 1, counted.fetch("count")
      assert_match(/1 matching passage in Medieval Latin/, counted.fetch("note"))
    end

    def test_an_unknown_stage_is_a_usage_error_naming_the_stages_held
      seed
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        tools.call("nabu_concord", { "query" => "concremavit", "lang" => "lat:cls" })
      end
      assert_match(/lat:cla \(Classical Latin\)/, error.message)
    end

    # A row whose keyword cannot be found in the line as written is marked
    # and counted, never drawn as context.
    def test_an_unlocated_row_is_marked_and_counted
      source = Nabu::Store::Source.create(slug: "s", name: "S", adapter_class: "TestAdapter", license_class: "open")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:u", title: "u", language: "lat",
                                         content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:u:1", sequence: 0, language: "lat",
                                  text: "qui dum rebellantes", text_normalized: "ignotum verbum",
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      data = payload(tools.call("nabu_concord", { "query" => "ignotum" }))
      row = data.fetch("rows").first
      assert_equal false, row.fetch("located")
      assert_equal ["", "", ""], [row.fetch("left"), row.fetch("keyword"), row.fetch("right")]
      assert_equal 1, data.fetch("unlocated")
      assert_match(/1 match whose word could not be shown in context/, data.fetch("unlocated_note"))
    end
  end
end
