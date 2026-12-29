# frozen_string_literal: true

require "test_helper"
require "shellwords"
require "tmpdir"

module MCP
  # nabu_keywords: the `nabu keywords` list for the assistant, every
  # reading rule stated in `reading`. The record's `command` is run
  # through the real command table and must list the same rows.
  class ToolsKeywordsTest < Minitest::Test
    def setup
      @root = Dir.mktmpdir("nabu-keywords-tool")
      @config = Nabu::Config.new(canonical_dir: File.join(@root, "canonical"), db_dir: File.join(@root, "db"),
                                 sources_path: File.join(@root, "sources.yml"),
                                 config_path: File.join(@root, "config", "nabu.yml"))
      FileUtils.mkdir_p(@config.db_dir)
      catalog = Nabu::Store.connect(@config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      catalog.disconnect
    end

    def teardown
      FileUtils.rm_rf(@root)
    end

    # 4th c. BCE: 1,000 words — δικαστής 40, β 30, καί 100; 2nd c. CE:
    # 4,000 words — δικαστής 4, καί 400, ἰατρός 50.
    def seed(catalog)
      source = Nabu::Store::Source.create(slug: "texts", name: "T", adapter_class: "X", license_class: "open")
      { -4 => [1_000, { "δικαστησ" => 40, "β" => 30, "και" => 100 }],
        2 => [4_000, { "δικαστησ" => 4, "και" => 400, "ιατροσ" => 50 }] }.each do |century, (size, cells)|
        catalog[:lemma_denominators].insert(language: "grc", century: century, basis: "composition", grade: "silver",
                                            source_id: source.id, attestations: size)
        cells.each do |lemma, count|
          catalog[:lemma_rollup].insert(lemma: lemma, language: "grc", century: century, basis: "composition",
                                        grade: "silver", source_id: source.id, occurrences: count, documents: 1)
        end
      end
    end

    def call(args)
      catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
      with_config { Nabu::MCP::Tools.new(catalog: catalog, fulltext: nil).call("nabu_keywords", args) }
    ensure
      catalog&.disconnect
    end

    def payload(args) = JSON.parse(call(args)[:content].fetch(0).fetch(:text))

    # "tier" named two things in the tools: lemma_tier is the gold/silver
    # grade; tier given gold or silver is its old spelling, read for one
    # release, with the same answer.
    def test_lemma_tier_names_the_grade_and_tier_still_reads_it
      asked = { "lang" => "grc", "century" => -4, "against" => 2 }
      named = payload(asked.merge("lemma_tier" => "silver")).fetch("rows")
      assert_equal named, payload(asked.merge("tier" => "silver")).fetch("rows")
      assert_empty payload(asked.merge("lemma_tier" => "gold")).fetch("rows", [])
      refused = assert_raises(Nabu::MCP::Tools::InvalidArguments) { call(asked.merge("lemma_tier" => "core")) }
      assert_match(/lemma_tier is one of gold, silver/, refused.message)
    end

    def test_the_list_carries_measures_unit_and_every_reading_rule
      body = payload({ "lang" => "grc", "century" => -4, "against" => 2 })
      assert_equal %w[keywords ok], body.values_at("type", "status")
      assert_equal "4th c. BCE", body.dig("a", "century")
      assert_equal "passage attestations", body.fetch("unit")
      row = body.fetch("rows").first
      assert_equal ["δικαστησ", 40, 4], row.values_at("lemma", "in_a", "in_b")
      assert_in_delta Math.log2((40 / 1_000.0) / (4 / 4_000.0)), row.fetch("log_ratio"), 0.01
      assert_equal %w[δικαστησ], body.fetch("rows").map { |r| r["lemma"] }, "β is closed class by form"
      reading = body.fetch("reading")
      assert_equal "whole", reading.fetch("compared")
      assert_equal [1.0, 5], reading.values_at("min_ratio", "min")
      assert_equal({ "kept" => false, "by_form" => true, "by_part_of_speech" => false, "left_out" => 1 },
                   reading.fetch("closed_class"))
      assert_equal "nabu keywords --lang grc --century=-4 --against 2", body.fetch("command")
      kept = payload({ "lang" => "grc", "century" => -4, "against" => 2, "all_words" => true })
      assert_includes kept.fetch("rows").map { |r| r["lemma"] }, "β"
      assert_equal "nabu keywords --lang grc --century=-4 --against 2 --all-words", kept.fetch("command")
    end

    # The command line under the answer lists the same rows.
    def test_the_command_lists_the_same_rows
      body = payload({ "lang" => "grc", "century" => -4, "against" => 2, "min" => 1 })
      argv = Shellwords.split(body.fetch("command"))
      assert_equal "nabu", argv.shift
      out, = with_config { capture_io { Nabu::CLI.start(argv) } }
      cli = out.lines.grep(/^    \S+\s+\d+\s+\d+\s+\d+\.\d\s+-?\d+\.\d\d$/).map { |line| line.split.first }
      assert_equal body.fetch("rows").map { |row| row.fetch("lemma") }, cli
    end

    def test_arguments_are_checked
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "lang" => "grc" }) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "lang" => "grc", "against" => 0 }) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "lang" => "grc", "against" => 2, "tier" => "x" }) }
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        call({ "lang" => "grc", "against_lang" => "lat:med" })
      end
      assert_match(/names a stage/, error.message)
    end

    def test_an_empty_subcorpus_is_a_state
      body = payload({ "lang" => "grc", "century" => -4, "against" => 7 })
      assert_equal "empty", body.fetch("status")
      assert_match(/holds no lemmatized words/, body.fetch("note"))
    end

    private

    def with_config
      original = Nabu::Config.method(:load)
      config = @config
      Nabu::Config.define_singleton_method(:load) { |*, **| config }
      yield
    ensure
      Nabu::Config.define_singleton_method(:load, original)
    end
  end
end
