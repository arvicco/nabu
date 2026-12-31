# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Nabu::Query::Bm25Replay: the index's bm25 order computed outside the
  # index for a query of common words and few matches — the same order as
  # `ORDER BY bm25(passages_fts)`, ties by rowid, on every query it takes;
  # nil on every query it does not, so the caller ranks in the index.
  class Bm25ReplayTest < Minitest::Test
    include StoreTestDB

    # The opening of Paradise Lost (1667), lines repeated and cut so that
    # lengths, repeated words and equal scores all occur.
    LINES = [
      "Of Mans First Disobedience, and the Fruit",
      "Of that Forbidden Tree, whose mortal tast",
      "Brought Death into the World, and all our woe,",
      "With loss of Eden, till one greater Man",
      "Restore us, and regain the blissful Seat,",
      "Sing Heav'nly Muse, that on the secret top",
      "Of Oreb, or of Sinai, didst inspire",
      "That Shepherd, who first taught the chosen Seed,",
      "In the Beginning how the Heav'ns and Earth",
      "Rose out of Chaos: Or if Sion Hill",
      "Of Mans First Disobedience, and the Fruit",
      "the fruit of the tree of the fruit of the world of the first man and of the first woe",
      "Of Mans First Disobedience"
    ].freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                          license_class: "open")
      document = Nabu::Store::Document.create(source_id: source.id, urn: "urn:d:pl", title: "Paradise Lost",
                                              language: "eng", content_sha256: "x", revision: 1)
      LINES.each_with_index do |line, i|
        Nabu::Store::Passage.create(document_id: document.id, urn: "urn:d:pl:#{i + 1}", sequence: i,
                                    language: "eng", text: line,
                                    text_normalized: Nabu::Normalize.search_form(line, language: "eng"),
                                    content_sha_raw: "x", revision: 1)
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def replay(**)
      Nabu::Query::Bm25Replay.new(catalog: @catalog, fulltext: @fulltext, floor: 0, **)
    end

    def index_order(match, limit:, offset: 0)
      @fulltext[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", match))
                              .order(Sequel.lit("bm25(passages_fts)")).limit(limit).offset(offset)
                              .select_map(Sequel.lit("rowid"))
    end

    QUERIES = ["of", "the fruit", "Of Mans First Disobedience", "of the", "of of", "first man",
               "heav", "sing", "fruit of the tree"].freeze

    def test_the_order_is_the_index_bm25_order
      QUERIES.each do |query|
        [1, 3, 20].each do |limit|
          assert_equal index_order(query, limit: limit), replay.ranked_ids(query, limit: limit),
                       "#{query.inspect}, limit #{limit}"
        end
        assert_equal index_order(query, limit: 3, offset: 2), replay.ranked_ids(query, limit: 3, offset: 2)
      end
    end

    # The common words are counted in forked shares of an index on disk;
    # the order is the same.
    def test_the_order_is_the_same_with_the_holders_counted_in_forked_shares
      Dir.mktmpdir("nabu-bm25") do |dir|
        path = File.join(dir, "fulltext.sqlite3")
        writer = Nabu::Store.connect_fulltext(path)
        Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: writer)
        writer.disconnect
        disk = Nabu::Store.connect_fulltext(path, readonly: true)
        begin
          forked = Nabu::Query::Bm25Replay.new(catalog: @catalog, fulltext: disk, floor: 0,
                                               counting: { workers: 2, share_floor: 0, shares: 2 })
          QUERIES.each do |query|
            assert_equal index_order(query, limit: 20), forked.ranked_ids(query, limit: 20), query
          end
        ensure
          disk.disconnect
        end
      end
    end

    def test_queries_it_does_not_take_are_left_to_the_index
      assert_nil replay.ranked_ids('"of mans"', limit: 5), "a quoted phrase"
      assert_nil replay.ranked_ids("of OR mans", limit: 5), "an operator"
      assert_nil replay.ranked_ids("fruit*", limit: 5), "a prefix"
      assert_nil replay.ranked_ids("text_normalized : fruit", limit: 5), "a column filter"
      assert_nil replay.ranked_ids("heav'nly", limit: 5), "a word the index reads as two"
      assert_nil replay(cap: 2).ranked_ids("of", limit: 5), "more matches than the cap"
      assert_nil Nabu::Query::Bm25Replay.new(catalog: @catalog, fulltext: @fulltext, floor: 100)
                                        .ranked_ids("of", limit: 5), "no word common enough to be slow"
    end

    # A row whose catalogue text is not the text the index holds (a sync
    # that has not reached the index yet) is not scored here.
    def test_a_row_the_index_holds_from_another_text_is_left_to_the_index
      refute_nil replay.ranked_ids("fruit", limit: 5)
      @catalog[:passages].where(urn: "urn:d:pl:1")
                         .update(text: "Of Womans First Obedience", text_normalized: "of womans first obedience",
                                 content_sha_raw: "f" * 64)
      assert_nil replay.ranked_ids("fruit", limit: 5)
    end
  end
end
