# frozen_string_literal: true

require "test_helper"

module Query
  # A plain query of several words with one very common word among them
  # (καί) whose hits include a book filed as one passage. The match is
  # bounded by the rare words; the cost was the snippet, which located the
  # common word's every occurrence by re-reading the whole text each time
  # (on the live library: over 300 s for "ἀργὸν καὶ ἀδιάκριτον", whose hits
  # hold a chronicle of a million characters). The snippet now reads the
  # text once, and a caller that reads more hits than it shows (the
  # precedence rule's fetch) builds the shown hits' snippets only.
  class SearchLongPassageTest < Minitest::Test
    include StoreTestDB

    BOOK = "#{'ὁ δὲ βασιλεὺς καὶ ὁ λαὸς καὶ οἱ ἄρχοντες, ' * 3_000}ἡ δὲ γῆ ἦν ἀργὸν καὶ ἀδιάκριτον, " \
           "#{'καὶ ἐγένετο οὕτως καὶ εἶπεν. ' * 3_000}".freeze
    HEXAPLA = "Σ. ἡ δὲ γῆ ἐγένετο ἀργὸν καὶ ἀδιάκριτον. Θ. ἡ δὲ γῆ ἦν κενὸν καὶ οὐθέν."

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                          license_class: "open")
      add(source, "urn:x:book", BOOK)
      add(source, "urn:x:hexapla", HEXAPLA)
      add(source, "urn:x:other", "καὶ ἀδιάκριτον μόνον")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def add(source, urn, text)
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: "grc",
                                              content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: document.id, urn: "#{urn}:1", sequence: 0, language: "grc",
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
                                  content_sha_raw: "x", revision: 1)
    end

    def searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext)

    def test_a_common_word_in_a_book_length_hit_answers_in_time
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      hits = searcher.run("ἀργὸν καὶ ἀδιάκριτον", limit: 10)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      assert_equal %w[urn:x:book:1 urn:x:hexapla:1].sort, hits.map(&:urn).sort
      book = hits.find { |hit| hit.urn == "urn:x:book:1" }
      assert_includes book.snippet, "⟪ἀργὸν⟫ ⟪καὶ⟫ ⟪ἀδιάκριτον⟫", "the window opens at the rare words"
      assert_operator elapsed, :<, 3.0, "a book of #{BOOK.length} characters, #{BOOK.scan('καὶ').size} καί"
    end

    def test_deferred_snippets_are_the_snippets_the_run_would_have_built
      query = "ἀργὸν καὶ ἀδιάκριτον"
      built = searcher.run(query, limit: 10)
      deferring = searcher
      bare = deferring.run(query, limit: 10, snippets: false)
      assert_equal built.map(&:urn), bare.map(&:urn), "the same hits in the same order"
      assert(bare.all? { |hit| hit.snippet.nil? && hit.elsewhere.empty? }, "no snippet is built")
      assert_equal built, deferring.with_snippets(bare), "byte for byte, the words elsewhere included"
      assert_equal built.last(1), deferring.with_snippets(bare.last(1)), "built for the hits asked only"
    end

    def test_the_rule_reads_hits_past_the_page_without_their_snippets
      deferring = searcher
      deferring.run("ἀργὸν καὶ ἀδιάκριτον", limit: 1, snippets: false)
      held = deferring.phrase_match_ids(cap: 10)
      extra = deferring.results_for(held)
      assert_equal 2, extra.size
      assert(extra.all? { |hit| hit.snippet.nil? }, "the holders past the page wait for #with_snippets")
      assert(deferring.with_snippets(extra).none? { |hit| hit.snippet.nil? })
    end

    # The precedence rule reads five ranked hits per hit shown; a page too
    # common to rank is a corpus-wide sample the rule never reorders, so
    # the reach applies to a ranked page only. (Drawing five times the
    # sample and showing its lowest ids made the page slow — a draw is a
    # posting seek per common word — and no longer corpus-wide.)
    def test_the_reach_past_the_page_is_read_on_a_ranked_page_only
      ranked = searcher.run("καὶ", limit: 1, reach: 3)
      assert_equal 3, ranked.size, "ranked: the page and the reach past it"
      sampled = searcher
      page = sampled.run("καὶ", limit: 1, reach: 3, ubiquity_threshold: 1)
      refute_nil sampled.rank_note
      assert_equal 1, page.size, "a sample is drawn for the page alone"
    end

    def test_the_command_line_and_the_tool_show_the_snippets_of_the_hits_shown
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
      result = tools.call("nabu_search", { "query" => "ἀργὸν καὶ ἀδιάκριτον", "limit" => 1 })
      matches = JSON.parse(result.dig(:content, 0, :text)).fetch("matches")
      assert_equal 1, matches.size
      assert_includes matches.first.fetch("snippet"), "⟪ἀργὸν⟫"
    end
  end
end
