# frozen_string_literal: true

require "test_helper"
require "shellwords"
require "tmpdir"

module MCP
  # nabu_collocates: the `nabu collocates` ranking for the assistant, and
  # the passages holding both lemmas with `with`. The record's `command`
  # is run through the real command table and must rank the same rows.
  class ToolsCollocatesTest < Minitest::Test
    def setup
      @root = Dir.mktmpdir("nabu-collocates-tool")
      @config = Nabu::Config.new(canonical_dir: File.join(@root, "canonical"), db_dir: File.join(@root, "db"),
                                 sources_path: File.join(@root, "sources.yml"),
                                 config_path: File.join(@root, "config", "nabu.yml"))
      FileUtils.mkdir_p(@config.db_dir)
      catalog = Nabu::Store.connect(@config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed
      fulltext = Nabu::Store.connect_fulltext(@config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      fulltext.disconnect
      catalog.disconnect
    end

    def teardown
      FileUtils.rm_rf(@root)
    end

    # λόγος in eight open passages: θεός in five, καί in seven; two
    # restricted passages hold λόγος and θεός as well.
    def seed
      open = Nabu::Store::Source.create(slug: "texts", name: "T", adapter_class: "X", license_class: "open")
      closed = Nabu::Store::Source.create(slug: "closed", name: "C", adapter_class: "X", license_class: "restricted")
      doc = document(open, "urn:t:open")
      5.times { |i| passage(doc, i + 1, %w[λόγος θεός καί]) }
      2.times { |i| passage(doc, i + 6, %w[λόγος καί]) }
      passage(doc, 8, %w[λόγος])
      held = document(closed, "urn:t:closed")
      2.times { |i| passage(held, i + 1, %w[λόγος θεός]) }
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                   content_sha256: "x", revision: 1)
    end

    def passage(doc, sequence, lemmas)
      tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence,
                                  language: "grc", text: lemmas.join(" "),
                                  text_normalized: Nabu::Normalize.search_form(lemmas.join(" "), language: "grc"),
                                  annotations_json: JSON.generate({ "tokens" => tokens }),
                                  content_sha_raw: "x", revision: 1)
    end

    def call(args)
      catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
      fulltext = Nabu::Store.connect_fulltext(@config.fulltext_path, readonly: true)
      Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext).call("nabu_collocates", args)
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    def payload(args) = JSON.parse(call(args)[:content].fetch(0).fetch(:text))

    def test_the_ranking_carries_counts_scores_and_what_together_means
      body = payload({ "lemma" => "λόγος", "lang" => "grc", "min" => 1 })
      assert_equal %w[collocates ok], body.values_at("type", "status")
      assert_equal [10, 10, false], body.values_at("node_passages", "read_passages", "sampled")
      theos = body.fetch("rows").first
      assert_equal ["θεός", 7, 7], theos.values_at("lemma", "together", "passages")
      assert_in_delta 14 + Math.log2(2.0 * 7 / 17), theos.fetch("log_dice"), 0.01
      assert_match(/same passage/, body.fetch("together"))
      assert_equal "nabu collocates λόγος --lang grc --min 1 --limit 10", body.fetch("command")
    end

    # The command line under the answer ranks the same rows.
    def test_the_command_ranks_the_same_rows
      body = payload({ "lemma" => "λόγος", "lang" => "grc", "min" => 1 })
      argv = Shellwords.split(body.fetch("command"))
      assert_equal "nabu", argv.shift
      out, = with_config { capture_io { Nabu::CLI.start(argv) } }
      cli = out.lines.grep(/^    \S+\s+\d+\s+\d+\s+\d+\.\d\d$/).map { |line| line.split.first }
      assert_equal body.fetch("rows").map { |row| row.fetch("lemma") }, cli
    end

    def test_with_lists_the_passages_holding_both_and_screens_restricted_ones
      body = payload({ "lemma" => "λόγος", "lang" => "grc", "with" => "θεός", "limit" => 3 })
      assert_equal "collocate_lines", body.fetch("type")
      assert_equal [7, 3], body.values_at("total", "shown")
      first = body.fetch("passages").first
      assert_equal ["urn:t:open:1", "grc", "open", "texts"],
                   first.values_at("urn", "language", "license_class", "source")
      held = payload({ "lemma" => "λόγος", "lang" => "grc", "with" => "θεός", "limit" => 50,
                       "include_restricted" => true })
      assert_includes held.fetch("passages").map { |row| row["license_class"] }, "restricted"
      screened = payload({ "lemma" => "λόγος", "lang" => "grc", "with" => "θεός", "limit" => 50 })
      refute_includes screened.fetch("passages").map { |row| row["license_class"] }, "restricted"
    end

    def test_arguments_are_checked
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "lemma" => "λόγος" }) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "lemma" => "λόγος", "lang" => "grc", "tier" => "x" }) }
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "lemma" => "λόγος", "lang" => "grc:koi" }) }
      assert_match(/names a stage/, error.message)
    end

    def test_no_index_is_a_state_note
      result = Nabu::MCP::Tools.new(catalog: Nabu::Store.connect("sqlite::memory:"), fulltext: nil)
                               .call("nabu_collocates", { "lemma" => "λόγος", "lang" => "grc" })
      refute result[:isError]
      assert_match(/lemma index/, result[:content].first[:text])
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
