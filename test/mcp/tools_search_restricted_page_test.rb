# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_search leaves the restricted licence classes out unless asked.
  # They are left out as the page is read, not after it: a page whose best
  # hits are restricted still fills with the open ones behind them, on
  # every lane. Passages are Vulgate verses (Genesis 1) as the live
  # catalogue holds them; the private shelf repeats a phrase of them so
  # its passages rank first.
  class ToolsSearchRestrictedPageTest < Minitest::Test
    include StoreTestDB

    VERSES = [
      ["gen:1.3", "dixitque Deus fiat lux et facta est lux"],
      ["gen:1.4", "et vidit Deus lucem quod esset bona et divisit lucem ac tenebras"],
      ["gen:1.5", "appellavitque lucem diem et tenebras noctem factumque est vespere et mane dies unus"]
    ].freeze
    PRIVATE = 12

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      open = Nabu::Store::Source.create(slug: "vulgate", name: "Vulgate", adapter_class: "TestAdapter",
                                        license_class: "open", enabled: true)
      secret = Nabu::Store::Source.create(slug: "adhoc", name: "Ad hoc", adapter_class: "TestAdapter",
                                          license_class: "research_private", enabled: true)
      doc = make_document(open, "urn:nabu:vulgate:bible")
      VERSES.each_with_index { |(ref, text), i| make_passage(doc, "urn:nabu:vulgate:#{ref}", text, i) }
      notes = make_document(secret, "urn:nabu:adhoc:notes")
      PRIVATE.times { |i| make_passage(notes, "urn:nabu:adhoc:notes:#{i + 1}", "lucem lucem", i) }
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, fuzzy_slugs: %w[vulgate adhoc])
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

    def open_verses = %w[urn:nabu:vulgate:gen:1.4 urn:nabu:vulgate:gen:1.5]

    def test_the_ranked_page_fills_past_the_restricted_hits
      assert_equal open_verses, urns(search({ "query" => "lucem", "limit" => 2 })).sort
      assert_equal 2, urns(search({ "query" => "lucem", "limit" => 2, "include_restricted" => true })).size
      assert(urns(search({ "query" => "lucem", "limit" => 2, "include_restricted" => true }))
               .all? { |urn| urn.start_with?("urn:nabu:adhoc:") }, "asked for, they rank first")
    end

    def test_the_proximity_page_fills_past_the_restricted_hits
      body = search({ "query" => "lucem", "near" => "lucem", "window" => 5, "limit" => 1 })
      assert_equal ["urn:nabu:vulgate:gen:1.4"], urns(body)
    end

    def test_the_fragment_page_fills_past_the_restricted_hits
      body = search({ "query" => "ucem", "fuzzy" => true, "limit" => 2 })
      assert_equal open_verses, urns(body).sort
    end
  end
end
