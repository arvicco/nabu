# frozen_string_literal: true

require "test_helper"

module MCP
  # The coverage line a search or concordance with no hits answers (the
  # "no matches" hint): read from the precompiled per-source census
  # (source_stats), never an aggregate over the passages — on the full
  # library that aggregate took minutes and held the single-threaded
  # server. Without the census the hint says so in a short line; it never
  # falls back to a scan.
  class ToolsCoverageHintTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      open = source("perseus-greek", "open")
      closed = source("adhoc", "restricted")
      passage(document(open, "urn:nabu:g:1", "grc"), "μῆνιν ἄειδε θεὰ")
      passage(document(open, "urn:nabu:l:1", "lat"), "arma virumque cano")
      passage(document(closed, "urn:nabu:x:1", "akk"), "ana belija")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @statements = []
      @catalog.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = lambda do |*, message|
          @statements << message.to_s
          ""
        end
      end
    end

    def teardown
      @fulltext.disconnect
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class,
                                 enabled: true)
    end

    def document(source, urn, language)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                   content_sha256: "x", revision: 1)
    end

    def passage(document, text)
      Nabu::Store::Passage.create(document_id: document.id, urn: "#{document.urn}:1", sequence: 1,
                                  language: document.language, text: text,
                                  text_normalized: Nabu::Normalize.search_form(text, language: document.language),
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)
    end

    def call(tool, args)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
      JSON.parse(tools.call(tool, args)[:content][0][:text])
    end

    def passage_aggregates
      @statements.grep(/GROUP BY/i).grep(/passages/)
    end

    def test_a_search_miss_reads_the_census_not_the_passages
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      @statements.clear
      body = call("nabu_search", { "query" => "xyzzyplugh" })

      assert_empty body.fetch("matches")
      assert_match(/corpus: 2 sources, 2 passages; languages: grc, lat/, body.fetch("coverage"),
                   "the held-out class is not counted, as before")
      assert_empty passage_aggregates, "no aggregate over the passages"
    end

    def test_a_concordance_miss_reads_the_census_too
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      @statements.clear
      body = call("nabu_concord", { "query" => "xyzzyplugh" })

      assert_match(/corpus: 2 sources, 2 passages/, body.fetch("coverage"))
      assert_empty passage_aggregates
    end

    def test_without_the_census_the_hint_is_short_and_scans_nothing
      @catalog[Nabu::Store::SourceStats::TABLE].delete
      @statements.clear
      body = call("nabu_search", { "query" => "xyzzyplugh" })

      assert_match(/census is not built/, body.fetch("coverage"))
      assert_match(/nabu_status/, body.fetch("coverage"))
      assert_empty passage_aggregates
    end
  end
end
