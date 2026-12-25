# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_lemma: the `nabu lemma` card for the assistant — the per-century
  # and per-stage curve with each cell's rate per million lemmatized words
  # and its denominator, the basis stated; read from the precompiled
  # rollups only. An unbuilt rollup is a JSON state, never isError.
  class ToolsLemmaTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "perseus", name: "p", adapter_class: "X", license_class: "open")
    end

    def call(args) = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil).call("nabu_lemma", args)
    def payload(result) = JSON.parse(result[:content].fetch(0).fetch(:text))

    def seed(tokens: false)
      key = Nabu::Normalize.search_form("λόγος", language: "grc")
      [[-4, 80, "grc:cla", 40_000], [2, 220, "grc:koi", 500_000]].each do |century, count, stage, words|
        @catalog[:lemma_rollup].insert(lemma: key, language: "grc", century: century, basis: "composition",
                                       stage: stage, grade: "gold", source_id: @source.id, occurrences: count,
                                       documents: 1, tokens: (count * 2 if tokens))
        @catalog[:lemma_denominators].insert(language: "grc", century: century, basis: "composition", stage: stage,
                                             grade: "gold", source_id: @source.id, attestations: words,
                                             tokens: (words * 4 if tokens))
      end
    end

    # With token counts the rates are tokens per million running words,
    # and the payload says so; the passage count stays beside them.
    def test_with_token_counts_the_rates_are_per_million_running_words
      seed(tokens: true)
      body = payload(call({ "lemma" => "λόγος", "language" => "grc" }))
      assert_equal "tokens", body.fetch("unit")
      bce = body.fetch("curve").first
      assert_equal 1000.0, bce.dig("per_million", "gold"), "160 tokens of 160,000 running words"
      assert_equal({ "gold" => 160_000, "silver" => 0 }, bce.fetch("words"))
      assert_equal 160, bce.dig("gold", "tokens")
      assert_equal 80, bce.dig("gold", "occurrences")
      assert_match(/every token.*repeated inside a passage counts each time/, body.dig("basis", "word"))
    end

    def test_the_profile_carries_rates_denominators_and_the_basis
      seed
      result = call({ "lemma" => "λόγος", "language" => "grc" })
      refute result[:isError]
      body = payload(result)
      assert_equal %w[lemma ok ok], body.values_at("type", "status", "denominators")
      bce, ce = body.fetch("curve")
      assert_equal "4th c. BCE", bce.fetch("century")
      assert_equal 2000.0, bce.dig("per_million", "gold")
      assert_equal 440.0, ce.dig("per_million", "gold")
      assert_equal({ "gold" => 500_000, "silver" => 0 }, ce.fetch("words"))
      assert_nil ce.dig("per_million", "silver"), "no silver words: no rate"
      assert_equal(%w[grc:cla grc:koi], body.fetch("stages").map { |row| row["stage"] })
      assert_match(/one distinct lemma in one passage/, body.dig("basis", "word"))
      assert_equal "passage attestations", body.fetch("unit")
      assert_equal 1.0, body.dig("basis", "dated_share", "gold")
      assert_equal [{ "source" => "perseus", "gold" => 300, "silver" => 0 }], body.fetch("sources")
    end

    def test_an_unbuilt_rollup_is_a_state_payload
      body = payload(call({ "lemma" => "λόγος" }))
      assert_equal "unbuilt", body.fetch("status")
      assert_match(/builders:refresh/, body.fetch("note"))
    end

    # The assistant's card of a Tibetan-script lemma keeps to Tibetan, as
    # the command line's does: a Latin row on the shared romanized key
    # "chos" stays out.
    def test_a_tibetan_script_lemma_card_keeps_to_tibetan
      key = Nabu::Normalize.search_form("ཆོས", language: "xct")
      { "xct" => 80, "lat" => 1 }.each do |language, count|
        @catalog[:lemma_rollup].insert(lemma: key, language: language, century: nil, basis: nil, grade: "silver",
                                       source_id: @source.id, occurrences: count, documents: 1)
      end
      body = payload(call({ "lemma" => "ཆོས" }))
      assert_equal [{ "source" => "perseus", "gold" => 0, "silver" => 80 }], body.fetch("sources")
      refute_match(/"lat"/, JSON.generate(body))
    end

    def test_a_lemma_is_required
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({}) }
    end
  end
end
