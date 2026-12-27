# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_search's paging pair: `offset` reads on past the first page in
  # the page's own order, and `total` puts the exact count (what `count`
  # answers, the command line's --count) beside the page. Passages are
  # Vulgate verses (Genesis 1, John 1) as the live catalogue holds them,
  # with one private passage that is never counted unless asked.
  class ToolsSearchPagingTest < Minitest::Test
    include StoreTestDB

    VERSES = [
      ["gen:1.1", "in principio creavit Deus caelum et terram"],
      ["gen:1.2", "terra autem erat inanis et vacua et tenebrae super faciem abyssi"],
      ["gen:1.3", "dixitque Deus fiat lux et facta est lux"],
      ["gen:1.4", "et vidit Deus lucem quod esset bona et divisit lucem ac tenebras"],
      ["jhn:1.1", "in principio erat Verbum et Verbum erat apud Deum et Deus erat Verbum"]
    ].freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      open = Nabu::Store::Source.create(slug: "vulgate", name: "Vulgate", adapter_class: "TestAdapter",
                                        license_class: "open", enabled: true)
      secret = Nabu::Store::Source.create(slug: "adhoc", name: "Ad hoc", adapter_class: "TestAdapter",
                                          license_class: "research_private", enabled: true)
      doc = make_document(open, "urn:nabu:vulgate:bible")
      VERSES.each_with_index { |(ref, text), i| make_passage(doc, "urn:nabu:vulgate:#{ref}", text, i) }
      make_passage(make_document(secret, "urn:nabu:adhoc:notes"), "urn:nabu:adhoc:notes:1", "Deus meus", 0)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def make_document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "Biblia", language: "lat",
                                   content_sha256: "x", revision: 1)
    end

    def make_passage(document, urn, text, sequence)
      Nabu::Store::Passage.create(document_id: document.id, urn: urn, sequence: sequence, language: "lat",
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)
    end

    def search(args)
      result = @tools.call("nabu_search", args)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def urns(body) = body.fetch("matches").map { |hit| hit["urn"] }

    def test_offset_reads_on_in_the_same_order
      whole = urns(search({ "query" => "Deus", "limit" => 50 }))

      assert_equal 4, whole.size
      second = search({ "query" => "Deus", "limit" => 2, "offset" => 2 })

      assert_equal whole[2, 2], urns(second)
      assert_equal 2, second["offset"]
      assert_match(/\Amatches 3–4 — /, second["note"])
    end

    def test_past_the_last_match_is_said_plainly
      body = search({ "query" => "Deus", "offset" => 10 })

      assert_empty body["matches"]
      assert_match(/no matches past the first 10/, body["note"])
    end

    def test_total_is_the_exact_count_beside_the_page_and_holds_private_text_out
      body = search({ "query" => "Deus", "limit" => 1, "total" => true })

      assert_equal 1, body["matches"].size
      assert_equal 4, body["total"], "the private passage is not counted"
      assert_equal search({ "query" => "Deus", "count" => true })["count"], body["total"]
      assert_equal 5, search({ "query" => "Deus", "total" => true, "include_restricted" => true })["total"]
    end

    # A count stopped at its time budget (SQLite interrupts the statement)
    # leaves the page standing and says so; it never fails the answer.
    def test_a_total_past_its_budget_is_said_not_waited_for
      @tools.define_singleton_method(:exact_total) do |*, **|
        raise Sequel::DatabaseError, "SQLite3::InterruptException: interrupted"
      end
      body = search({ "query" => "Deus", "limit" => 2, "total" => true })

      assert_equal 2, body["matches"].size
      refute body.key?("total")
      assert_match(/longer than #{Nabu::MCP::Tools::TOTAL_BUDGET_S} seconds/, body["total_note"])
    end

    def test_a_first_page_without_the_pair_is_unchanged
      body = search({ "query" => "Deus" })

      refute body.key?("offset")
      refute body.key?("total")
    end

    def test_the_pair_is_refused_where_it_cannot_apply
      [{ "query" => "Deus", "count" => true, "offset" => 2 },
       { "query" => "Deus", "near" => "caelum", "total" => true },
       { "query" => "Deus", "fuzzy" => true, "offset" => 2 },
       { "query" => "Deus", "offset" => -1 }].each do |args|
        assert_raises(Nabu::MCP::Tools::InvalidArguments, args.inspect) { @tools.call("nabu_search", args) }
      end
    end
  end
end
