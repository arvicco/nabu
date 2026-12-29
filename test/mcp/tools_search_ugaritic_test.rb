# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_search and nabu_concord on Ugaritic: the consonants as typed, the
  # alphabet read as the transliteration, each said in the notes. Lines
  # are the Copenhagen Ugarit Corpus's own (tf/0.4.0).
  class ToolsSearchUgariticTest < Minitest::Test
    include StoreTestDB

    LINES = [
      ["urn:nabu:cuc:ktu-1.179:I.35", "xxxnh . w ḫlm aṯt . iṯt . k yṯnyn . bn . ʿnm"],
      ["urn:nabu:cuc:ktu-1.2:IV.21", "bd bʿl . km . nšr b uṣbʿth . hlm . qdq"],
      ["urn:nabu:cuc:ktu-1.6:III.10", "b ḥlm . lṭpn . il d pid"]
    ].freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "cuc", name: "CUC", adapter_class: "TestAdapter",
                                          license_class: "open", enabled: true)
      LINES.each_with_index do |(urn, text), i|
        doc = Nabu::Store::Document.create(source_id: source.id, urn: urn.sub(/:[^:]+\z/, ""), title: urn,
                                           language: "uga", content_sha256: "x", revision: 1)
        Nabu::Store::Passage.create(document_id: doc.id, urn: urn, sequence: i, language: "uga", text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: "uga"),
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def call(tool, args)
      result = @tools.call(tool, args)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def test_search_keeps_the_consonants_and_reads_the_alphabet
      body = call("nabu_search", { "query" => "ḫlm", "source" => "cuc" })
      assert_equal(["urn:nabu:cuc:ktu-1.179:I.35"], body.fetch("matches").map { |hit| hit["urn"] })
      assert_match(/set aside/, body.fetch("note"))

      alphabet = call("nabu_search", { "query" => "𐎁𐎓𐎍" })
      assert_equal(["urn:nabu:cuc:ktu-1.2:IV.21"], alphabet.fetch("matches").map { |hit| hit["urn"] })
      assert_match(/read as bʿl/, alphabet.fetch("note"))
    end

    def test_concord_keeps_the_consonants
      body = call("nabu_concord", { "query" => "ḫlm", "source" => "cuc" })
      assert_equal(["urn:nabu:cuc:ktu-1.179:I.35"], body.fetch("rows").map { |row| row["urn"] })
      assert(body.fetch("notes").any? { |note| note.include?("set aside") })
    end
  end
end
