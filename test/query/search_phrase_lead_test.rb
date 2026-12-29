# frozen_string_literal: true

require "test_helper"

module Query
  # A query of words each too common to rank ("in principio erat
  # verbum": in, erat, principio all common) is served as a corpus-wide
  # sample. The words AS A PHRASE are selective even so: the passages that
  # hold the phrase are read first (inside a time budget), ranked like any
  # ranked page, and lead; the sample fills the rest; the note says which.
  class SearchPhraseLeadTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                          license_class: "open")
      add(source, "urn:x:john", "In principio erat Verbum, et Verbum erat apud Deum")
      add(source, "urn:x:homily", "Dicit enim euangelista: in principio erat uerbum, et cetera")
      6.times do |i|
        add(source, "urn:x:scatter#{i}", "erat in uia verbum dicens #{'et ' * i}in principio mundi")
      end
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

    def searcher = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext, rng: Random.new(3))

    HOLDERS = %w[urn:x:john:1 urn:x:homily:1].freeze

    def test_the_phrase_holders_lead_a_sampled_page_and_the_note_says_so
      search = searcher
      page = search.run("in principio erat verbum", limit: 5, ubiquity_threshold: 1)
      assert_equal 2, search.phrase_lead
      assert_equal HOLDERS.sort, page.first(2).map(&:urn).sort, "the holders of the phrase lead"
      assert_equal 5, page.size, "the sample fills the rest"
      assert(page.drop(2).all? { |hit| hit.urn.start_with?("urn:x:scatter") })
      assert_includes search.rank_note, "2 passages hold these words as one phrase"
      assert_includes search.rank_note, "sample"
    end

    def test_holders_that_fill_the_page_draw_no_sample_and_the_note_says_they_are_ranked
      search = searcher
      page = search.run("in principio erat verbum", limit: 2, ubiquity_threshold: 1)
      assert_equal HOLDERS.sort, page.map(&:urn).sort
      assert_equal "words too common to rank one by one; 2 passages hold them as one phrase: those are ranked",
                   search.rank_note
    end

    def test_a_ranked_page_is_as_it_was
      search = searcher
      search.run("in principio erat verbum", limit: 5)
      assert_nil search.rank_note
      assert_nil search.phrase_lead
    end

    def test_no_holder_leaves_the_sample_and_says_so
      search = searcher
      page = search.run("verbum principio", limit: 3, ubiquity_threshold: 1)
      assert_equal 0, search.phrase_lead
      assert_equal 3, page.size
      assert_includes search.rank_note, "no passage holds these words as one phrase"
    end

    def test_a_phrase_pass_out_of_time_leaves_the_sample_and_says_it_was_cut
      search = searcher
      search.phrase_budget = 0
      page = search.run("in principio erat verbum", limit: 3, ubiquity_threshold: 1)
      assert_nil search.phrase_lead
      assert_equal 3, page.size
      assert_includes search.rank_note, "the phrase pass was cut"
    end

    def test_a_phrase_too_common_to_rank_is_not_ranked
      search = searcher
      search.phrase_rank_cap = 1
      search.run("in principio erat verbum", limit: 3, ubiquity_threshold: 1)
      assert_nil search.phrase_lead
      assert_includes search.rank_note, "more than 1 passage holds these words as one phrase"
    end

    # The holders are ranked under the index's own filters (language,
    # source): bm25 over the phrase read every source's holders before the
    # id list kept the page's ("de bzhin gshegs pa" in one source: 0.60 s
    # against 0.17 s on the live index).
    def test_the_holders_are_ranked_under_the_index_side_filters
      statements = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| statements << message if message.include?("bm25") }
      end
      search = searcher
      page = search.run("in principio erat verbum", source: "open", limit: 5, ubiquity_threshold: 1)
      assert_equal HOLDERS.sort, page.first(2).map(&:urn).sort
      ranked = statements.grep(/IN \(/)
      refute_empty ranked, "the holders were ranked"
      assert(ranked.all? { |sql| sql.include?("source :") }, "the ranked read carries the source filter")
    end

    # The precedence rule's reach asks for the ids the phrase selects: the
    # phrase pass has read them already, and they are not read a third
    # time (0.36 s of "in the beginning was the word" on the live index).
    def test_the_rules_reach_reuses_the_holders_the_pass_read
      search = searcher
      search.run("in principio erat verbum", limit: 5, ubiquity_threshold: 1)
      statements = []
      @fulltext.loggers << Logger.new(StringIO.new).tap do |logger|
        logger.formatter = proc { |_, _, _, message| statements << message if message.include?("MATCH") }
      end
      ids = search.phrase_match_ids(cap: 10)
      assert_equal 2, ids.size
      assert_empty statements, "no second read of the phrase"
      assert_nil search.phrase_match_ids(cap: 1), "past the cap, as a read would say"
    end

    # Wylie writes the a-chung with an apostrophe ("'di skad bdag gis thos
    # pa"): a word that carries one is still a plain word, and its phrase
    # leads as any other.
    def test_an_apostrophe_inside_the_words_keeps_the_phrase
      search = searcher
      search.run("in principio erat verbum'", limit: 5, ubiquity_threshold: 1)
      assert_equal 2, search.phrase_lead
    end

    # Tibetan script writes no spaces: the tsheg between syllables is the
    # word break, as the index reads it. A homage typed in script is a
    # phrase of its syllables like any other; one syllable is one word.
    def test_tibetan_syllables_joined_by_the_tsheg_are_the_words_of_a_phrase
      search = searcher
      assert_equal ['"ཤེས རབ ཀྱི ཕ རོལ ཏུ ཕྱིན པ"'], search.send(:phrase_variants, ["ཤེས་རབ་ཀྱི་ཕ་རོལ་ཏུ་ཕྱིན་པ།"])
      assert_empty search.send(:phrase_variants, ["ཤེས་"])
      assert_equal ['"in principio"'], search.send(:phrase_variants, ["in  principio"])
    end

    def test_one_word_has_no_phrase
      search = searcher
      search.run("erat", limit: 3, ubiquity_threshold: 1)
      assert_nil search.phrase_lead
      assert_equal Nabu::Query::Search::RANK_SKIP_NOTE, search.rank_note
    end

    # The precedence rule orders the holders as on a ranked page and
    # leaves the sample after them as drawn.
    def test_the_rule_orders_the_holders_only
      search = searcher
      page = search.run("in principio erat verbum", limit: 5, ubiquity_threshold: 1)
      copies = Nabu::Query::PassageCopies.new(catalog: @catalog, fulltext: @fulltext)
      ordered = Nabu::Query::Precedence.page_order(page, query: "in principio erat verbum", lang: nil,
                                                         catalog: @catalog, copies: copies, searcher: search)
      assert_equal page.first(2).map(&:urn).sort, ordered.first(2).map(&:urn).sort
      assert_equal page.drop(2).map(&:urn), ordered.drop(2).map(&:urn), "the sample keeps its order"
    end

    def test_the_tool_page_leads_with_the_holders
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
      original = Nabu::Query::Search.method(:ubiquity_threshold)
      Nabu::Query::Search.singleton_class.define_method(:ubiquity_threshold) { 1 }
      result = tools.call("nabu_search", { "query" => "in principio erat verbum", "limit" => 4 })
      body = JSON.parse(result.dig(:content, 0, :text))
      assert_equal HOLDERS.sort, body.fetch("matches").first(2).map { |hit| hit["urn"] }.sort
      assert_includes body.fetch("note"), "hold these words as one phrase"
    ensure
      Nabu::Query::Search.singleton_class.define_method(:ubiquity_threshold, original)
    end
  end
end
