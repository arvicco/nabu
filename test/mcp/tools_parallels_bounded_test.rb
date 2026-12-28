# frozen_string_literal: true

require "test_helper"
require "json"

module MCP
  # nabu_parallels runs the bounded interactive engine
  # (Query::ParallelsBounded): every answer says what it compared, and a
  # partial one says so in its note and with `partial: true`.
  class ToolsParallelsBoundedTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                           license_class: "open", enabled: true)
      @sequence = 0
    end

    def teardown
      @fulltext.disconnect
    end

    def passage(urn, text)
      document = Nabu::Store::Document.create(source_id: @source.id, urn: urn.sub(/:[^:]+\z/, ""), title: urn,
                                              language: "lat", content_sha256: "x", revision: 1)
      @sequence += 1
      Nabu::Store::Passage.create(document_id: document.id, urn: urn, sequence: @sequence, language: "lat", text: text,
                                  text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)
    end

    def call(args)
      JSON.parse(Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext).call("nabu_parallels", args)
                                 .fetch(:content).first.fetch(:text))
    end

    # Distinct words ("nox" and a number — Latin folding leaves both as
    # they are), so every four in a row is its own run.
    def words(count)
      Array.new(count) { |i| "nox#{i}" }
    end

    def test_a_short_passage_says_it_compared_every_run
      text = words(12).join(" ")
      passage("urn:a:anchor:1", text)
      passage("urn:q:quote:1", "dixit #{text}")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      answer = call({ "urn" => "urn:a:anchor:1" })
      assert_equal({ "runs" => 9, "runs_total" => 9, "rarest_first" => false, "rare_words" => 0,
                     "rare_words_total" => 0 }, answer["compared"])
      refute answer.key?("partial")
      assert_equal(["urn:q:quote:1"], answer["hits"].map { |hit| hit["urn"] })
    end

    def test_a_long_passage_says_it_compared_only_its_rarest_runs
      max = Nabu::Query::ParallelsBounded::LIMITS.max_runs
      text = words(max + 10).join(" ")
      passage("urn:a:anchor:1", text)
      passage("urn:q:quote:1", "dixit #{text}")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

      answer = call({ "urn" => "urn:a:anchor:1" })
      assert answer["partial"]
      assert_equal max, answer.dig("compared", "runs")
      assert_equal max + 7, answer.dig("compared", "runs_total")
      assert answer["note"].start_with?("compared the #{max} rarest of #{max + 7} four-word runs; "), answer["note"]
      assert_equal(["urn:q:quote:1"], answer["hits"].map { |hit| hit["urn"] })
    end
  end
end
