# frozen_string_literal: true

require "test_helper"

module Query
  # A plain query of several words requires every word; a long passage can
  # hold some of them far from the snippet's window, where the reader sees
  # only the marked ones and takes the hit for a match on fewer words. The
  # hit says which of the query's words stand elsewhere in the passage.
  class SearchElsewhereTest < Minitest::Test
    include StoreTestDB

    CELSUS = ("Ut alimenta sanis corporibus agricultura, sic sanitatem aegris medicina promittit. " \
             "#{'Haec nusquam quidem non est. ' * 4}Itaque medicina diuisa est, aliis rationalem artem. " \
             "#{'Quod si morbos haec causae faciunt. ' * 4}aliud in Aegypto, aliud in Gallia. " \
             "Quibus tanto magis omnis obseruatio necessaria est.").freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                          license_class: "open")
      add(source, "urn:x:caesar", "Gallia est omnis divisa in partes tres")
      add(source, "urn:x:celsus", CELSUS)
      add(source, "urn:x:other", "est modus in rebus")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def add(source, urn, text)
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "lat",
                                              content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: document.id, urn: "#{urn}:1", sequence: 0, language: "lat",
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                  content_sha_raw: "x", revision: 1)
    end

    def search(query) = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).run(query)

    def test_every_word_of_a_plain_query_is_required
      urns = search("Gallia est omnis divisa").map(&:urn)
      assert_equal ["urn:x:caesar:1", "urn:x:celsus:1"].sort, urns.sort, "a passage holding only est is no hit"
    end

    def test_a_hit_names_the_query_words_that_stand_outside_its_window
      hits = search("Gallia est omnis divisa").to_h { |hit| [hit.urn, hit] }
      assert_equal [], hits.fetch("urn:x:caesar:1").elsewhere, "every word is marked in the window"
      celsus = hits.fetch("urn:x:celsus:1")
      refute_includes celsus.snippet, "⟪Gallia⟫"
      assert_equal %w[Gallia omnis].sort, celsus.elsewhere.sort
    end

    def test_a_quoted_phrase_is_named_whole
      celsus = search('"medicina diuisa" Gallia').find { |hit| hit.urn == "urn:x:celsus:1" }
      assert_includes celsus.snippet, "⟪medicina diuisa⟫"
      assert_equal ["Gallia"], celsus.elsewhere
    end

    def test_one_word_names_nothing
      search("est").each { |hit| assert_equal [], hit.elsewhere }
    end

    def test_the_tool_record_carries_the_words_only_when_there_are_some
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
      result = tools.call("nabu_search", { "query" => "Gallia est omnis divisa" })
      matches = JSON.parse(result.dig(:content, 0, :text)).fetch("matches").to_h { |hit| [hit["urn"], hit] }
      assert_equal %w[Gallia omnis].sort, matches.fetch("urn:x:celsus:1").fetch("elsewhere").sort
      refute matches.fetch("urn:x:caesar:1").key?("elsewhere")
    end

    # The help's syntax lines: OR is an ordinary word, folded to lowercase.
    def test_or_is_an_ordinary_word
      assert_empty search("Gallia OR modus"), "no passage holds gallia, or and modus together"
    end
  end
end
