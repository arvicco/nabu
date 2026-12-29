# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_kind: the `nabu kind census` board as a record — the class
  # families from the precompiled kind_stats rows, the honesty buckets
  # beside them, and the two worklists (unmapped raw values, uncovered
  # open-vocabulary values), each bounded with its total. The raw values
  # are EDR's and CDLI's own genre strings.
  class ToolsKindTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @edr = source("edr", live: 2)
      @cdli = source("cdli", live: 4)
      source("bare", live: 2)
      stat(@edr, "funerary", 2)
      stat(@edr, nil, 2)
      stat(@cdli, "funerary", 1)
      stat(@cdli, "legal", 1)
      stat(@cdli, "unmapped", 2)
      stat(@cdli, "unknown", 1)
      stat(@cdli, nil, 4)
      stat(@cdli, "#{Nabu::Store::KindBuilder::UNCOVERED_PREFIX}Babylonian chronicle", 3)
      stat(@edr, "#{Nabu::Store::KindBuilder::UNCOVERED_PREFIX}tituli sacri", 1)
      stat(@cdli, Nabu::Store::KindBuilder::UNCOVERED_PREFIX, 3)
      stat(@edr, Nabu::Store::KindBuilder::UNCOVERED_PREFIX, 1)
      unmapped("Lexical; school", 1)
      unmapped("Scientific", 1)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil)
    end

    def source(slug, live:)
      src = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "X", license_class: "open")
      @catalog[:source_stats].insert(source_id: src.id, live_documents: live, updated_at: Time.now, note: "")
      src
    end

    def stat(src, head, documents)
      @catalog[:kind_stats].insert(source_id: src.id, head: head, documents: documents)
    end

    def unmapped(raw, count)
      count.times do
        doc = Nabu::Store::Document.create(source_id: @cdli.id, urn: "urn:t:#{raw}:#{rand(1 << 30)}", title: "t",
                                           language: "akk", content_sha256: "x", revision: 1, withdrawn: false)
        @catalog[:document_facets].insert(document_id: doc.id, facet: Nabu::Query::KindCensus::FACET,
                                          value: "unmapped", raw: raw)
      end
    end

    def call(args)
      result = @tools.call("nabu_kind", args)
      refute result[:isError], result.dig(:content, 0, :text)
      text = result.dig(:content, 0, :text)
      text.start_with?("{") ? JSON.parse(text) : text
    end

    def test_the_census_gives_each_class_with_its_documents_and_sources
      census = call({})

      assert_equal "kinds", census["type"]
      assert_equal [{ "class" => "funerary", "documents" => 3, "sources" => 2 },
                    { "class" => "legal", "documents" => 1, "sources" => 1 }], census["classes"]
      assert_equal 2, census["unmapped_documents"]
      assert_equal 1, census["unknown_documents"]
      assert_equal({ "values" => 2, "documents" => 4, "sources" => 2 }, census["uncovered"])
      assert_equal 6, census["classified_documents"]
      assert_equal({ "sources" => 1, "documents" => 2 }, census["unclassified"])
      assert_equal "nabu kind census", census["command"]
    end

    def test_the_unmapped_values_are_listed_per_source
      list = call({ "unmapped" => true })

      assert_equal "kind_unmapped", list["type"]
      assert_equal 2, list["total"]
      assert_equal(%w[cdli cdli], list["rows"].map { |row| row["source"] })
      assert_includes list["rows"].map { |row| row["value"] }, "Scientific"
      assert_equal "nabu kind census --unmapped", list["command"]
    end

    def test_the_uncovered_values_are_bounded_with_their_total
      list = call({ "uncovered" => true, "limit" => 1 })

      assert_equal 2, list["total"]
      assert_equal [{ "source" => "cdli", "value" => "Babylonian chronicle", "documents" => 3 }], list["rows"]
      assert_match(/showing 1 of 2/, list["note"])
      assert_equal "nabu kind census --uncovered --limit 1", list["command"]
    end

    # Asked for one class, the tool names the sources holding it — the
    # census row's source count opened up.
    def test_a_class_names_the_sources_holding_it
      list = call({ "class" => "funerary" })

      assert_equal "kind_class", list["type"]
      assert_equal "funerary", list["class"]
      assert_equal 3, list["documents"]
      assert_equal [{ "source" => "edr", "documents" => 2 }, { "source" => "cdli", "documents" => 1 }], list["rows"]
      assert_equal "nabu kind census --class funerary", list["command"]
    end

    def test_a_class_the_library_does_not_hold_is_said_in_words
      assert_match(/no document of the class "letter".*funerary, legal/, call({ "class" => "letter" }))
    end

    def test_one_list_at_a_time
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_kind", { "unmapped" => true, "uncovered" => true })
      end
    end

    def test_an_unbuilt_census_is_said_in_words
      @catalog.drop_table(:kind_stats)

      assert_match(/not built/, call({}))
    end
  end
end
