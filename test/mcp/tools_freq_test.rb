# frozen_string_literal: true

require "test_helper"
require "shellwords"
require "tmpdir"

module MCP
  # nabu_freq and `nabu freq`: the commonest words or lemmas of a language,
  # a source or a document, counted and per million; the command prints
  # the tool's record, and --json prints it as it is.
  class ToolsFreqTest < Minitest::Test
    def setup
      @root = Dir.mktmpdir("nabu-freq-tool")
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

    # One Greek document of four verses: λόγος in three, θεός in two, καί
    # in four (twice in the last) — ten words in all.
    def seed
      source = Nabu::Store::Source.create(slug: "texts", name: "T", adapter_class: "X", license_class: "open")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:t:doc", title: "doc", language: "grc",
                                         content_sha256: "x", revision: 1)
      [%w[λόγος καί], %w[λόγος θεός καί], %w[λόγος καί], %w[θεός καί καί]].each_with_index do |words, i|
        tokens = words.map { |word| { "lemma" => word, "form" => word } }
        Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:t:doc:#{i + 1}", sequence: i + 1, language: "grc",
                                    text: words.join(" "),
                                    text_normalized: Nabu::Normalize.search_form(words.join(" "), language: "grc"),
                                    annotations_json: JSON.generate({ "tokens" => tokens }),
                                    content_sha_raw: "x", revision: 1)
      end
    end

    def call(args)
      catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
      fulltext = Nabu::Store.connect_fulltext(@config.fulltext_path, readonly: true)
      Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext).call("nabu_freq", args)
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    def payload(args) = JSON.parse(call(args)[:content].fetch(0).fetch(:text))

    def test_word_forms_of_a_document_exact
      body = payload({ "urn" => "urn:t:doc" })
      assert_equal %w[freq ok], body.values_at("type", "status")
      assert_equal [10, true], body.values_at("total", "whole")
      # Shown as written, the index token beside it.
      assert_equal([["καί", "και", 5], ["λόγος", "λογοσ", 3], ["θεός", "θεοσ", 2]],
                   body.fetch("rows").map { |row| row.values_at("word", "token", "count") })
      assert_in_delta 500_000.0, body.fetch("rows").first.fetch("per_million"), 0.1
      assert_equal "nabu freq urn:t:doc", body.fetch("command")
    end

    # Lemmas of the document: one attestation per lemma per passage, so the
    # doubled καί of the last verse counts once.
    def test_lemmas_of_a_document_and_of_a_language
      body = payload({ "urn" => "urn:t:doc", "lemma" => true })
      assert_equal "lemmas", body.fetch("unit")
      assert_equal([["καί", 4], ["λόγος", 3], ["θεός", 2]],
                   body.fetch("rows").map { |row| row.values_at("lemma", "count") })
      language = payload({ "lang" => "grc", "lemma" => true })
      assert_includes %w[ok empty], language.fetch("status")
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "lang" => "grc", "lemma" => true, "from" => 1 }) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({}) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call({ "urn" => "urn:t:none", "lemma" => true }) }
    end

    def test_the_command_prints_the_record_and_json_is_it
      out, = with_config { capture_io { Nabu::CLI.start(%w[freq urn:t:doc]) } }
      assert_match(/frequency list of urn:t:doc — word forms/, out)
      assert_match(/^\s+1\s+καί\s+5\s+500000\.0$/, out)
      json, = with_config { capture_io { Nabu::CLI.start(%w[freq urn:t:doc --lemma --json]) } }
      assert_equal payload({ "urn" => "urn:t:doc", "lemma" => true, "limit" => 30 }).fetch("rows"),
                   JSON.parse(json).fetch("rows")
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
