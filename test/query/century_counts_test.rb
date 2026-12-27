# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # The counted path of `vocab --by-century` (Query::CenturyCounts): the
  # words and documents a one-word query names, counted in grouped SQL off
  # the index's per-token record and the catalog's two narrow passage
  # indexes instead of reading every matching passage row. It must give
  # exactly the answer the passage-by-passage path gives; it is taken only
  # when the index is current for every source (so it holds no withdrawn
  # row) and the query word is a token the index stores as typed.
  class CenturyCountsTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-century-counts")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
    end

    def teardown
      @fulltext&.disconnect
      @file_catalog&.disconnect
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    # +texts+: strings (in the document's language) or [text, language]
    # pairs (a passage in another language than its document).
    def seed(urn, texts, not_before, not_after, language: "grc", withdrawn: [])
      doc = Nabu::Store::Document.create(source_id: @source.id, urn: urn, title: urn, language: language,
                                         content_sha256: urn, revision: 1, withdrawn: false)
      Array(texts).each_with_index do |entry, i|
        text, lang = entry.is_a?(Array) ? entry : [entry, language]
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{urn}:#{i + 1}", sequence: i + 1, language: lang,
          text: text, text_normalized: Nabu::Normalize.search_form(text, language: lang),
          content_sha_raw: "#{urn}#{i}", revision: 1, withdrawn: withdrawn.include?(i)
        )
      end
      @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                      precision: "x", axis_source: "hgv")
    end

    def corpus
      seed("urn:a", ["ὁ στρατηγὸς καὶ οἱ στρατηγοὶ καὶ", "στρατηγία μεγάλη καὶ"], -113, -113)
      seed("urn:b", ["στρατηγὸς κακός", ["et καὶ strategus", "lat"], "τέλος καὶ"], 591, 602)
      seed("urn:c", ["νομάρχης ἀγαθός", "καὶ καὶ καὶ"], 520, 540, withdrawn: [1])
      seed("urn:d", ["καὶ μόνον"], 40, 60)
      seed("urn:e", ["καὶ ἔτι"], 45, 70)
      seed("urn:lat", ["strategus bonus", ["καὶ γάρ", "grc"]], 550, 560, language: "lat")
    end

    # Index, build the denominators, and record the index as current for
    # the source (what a full rebuild or a slice refresh records).
    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      live = @catalog[:passages].where(withdrawn: false).count
      Nabu::Store::SourceAggregates.set_counts!(@catalog, { @source.id => [6, live] })
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
    end

    def behind!
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @source.id)
    end

    def counts(catalog: @catalog, **)
      Nabu::Query::CenturyCounts.new(catalog: catalog, fulltext: @fulltext, **)
    end

    def run_century(**)
      Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext).run(**)
    end

    QUERIES = [["καὶ", "grc"], ["καὶ", nil], ["στρατηγ*", "grc"], ["στρατηγ*", nil], ["στρατηγος", "grc"],
               ["strategus", "lat"], ["strategus", nil], ["absent", "grc"]].freeze

    # The counted answer equals the passage-by-passage one, word for word
    # and document for document, for bare words, prefixes, with and
    # without a language — passages in another language than their
    # document and withdrawn passages included.
    def test_the_counted_answer_is_the_passage_by_passage_answer
      corpus
      index!
      counted = QUERIES.map { |query, lang| run_century(query: query, lang: lang) }
      behind!
      read = QUERIES.map { |query, lang| run_century(query: query, lang: lang) }
      assert_equal read, counted
      kai = counted.first
      assert_equal :given, kai.rate
      assert_equal([["2nd c. BCE", 1, 3], ["1st c. CE", 2, 2], ["6th c. CE", 1, 1]],
                   kai.buckets.map { |bucket| [bucket.label, bucket.documents, bucket.words] })
    end

    def test_it_counts_only_while_the_index_is_current_for_every_source
      corpus
      index!
      refute_nil counts.document_words(["και"], lang: "grc")
      behind!
      assert_nil counts.document_words(["και"], lang: "grc")
    end

    # A source with documents but no recorded index state is unknown, so
    # the passages are read.
    def test_a_source_without_a_recorded_index_state_is_read
      corpus
      index!
      @catalog[:source_aggregates].delete
      assert_nil counts.document_words(["και"], lang: "grc")
    end

    def test_per_document_words_without_and_with_a_language
      corpus
      index!
      ids = @catalog[:documents].select_hash(:urn, :id)
      assert_equal({ ids["urn:a"] => 3, ids["urn:b"] => 1, ids["urn:d"] => 1, ids["urn:e"] => 1,
                     ids["urn:lat"] => 1 },
                   counts.document_words(["και"], lang: "grc"))
      assert_equal 2, counts.document_words(["και"], lang: nil)[ids["urn:b"]]
    end

    # A word the tokenizer stores otherwise than typed (a final sigma),
    # or one that could name the index's own language/source tokens, is
    # left to the passage-by-passage path.
    def test_a_word_the_index_stores_otherwise_is_left_to_the_passages
      corpus
      index!
      assert_nil counts.document_words(["λογος"], lang: "grc")
      assert_nil counts.document_words(["0langgrc"], lang: nil)
      assert_nil counts.document_words(["0*"], lang: nil)
    end

    # Several worker processes over ranges of the index give the same
    # per-document words as one.
    def test_forked_workers_give_the_same_words_as_one_process
      corpus
      index!
      path = File.join(@dir, "catalog.sqlite3")
      @file_catalog = StoreTestDB::Templates.copy!(from: @catalog, to: Nabu::Store.connect(path))
      shares = counts(catalog: @file_catalog, workers: 3, fork_floor: 0).send(:ranges, ["και"])
      assert_equal 3, shares.size
      %w[grc].push(nil).each do |lang|
        one = counts(catalog: @file_catalog, workers: 1).document_words(["και"], lang: lang)
        many = counts(catalog: @file_catalog, workers: 3, fork_floor: 0).document_words(["και"], lang: lang)
        refute_empty one
        assert_equal one, many
      end
    end

    # The whole command answer through forked workers equals the answer
    # read passage by passage.
    def test_forked_workers_give_the_passage_by_passage_answer
      corpus
      index!
      path = File.join(@dir, "catalog.sqlite3")
      @file_catalog = StoreTestDB::Templates.copy!(from: @catalog, to: Nabu::Store.connect(path))
      century = Nabu::Query::Century.new(catalog: @file_catalog, fulltext: @fulltext,
                                         counting: { workers: 3, fork_floor: 0 })
      counted = QUERIES.map { |query, lang| century.run(query: query, lang: lang) }
      Nabu::Store::SourceAggregates.mark_behind!(@file_catalog, @source.id)
      read = QUERIES.map { |query, lang| century.run(query: query, lang: lang) }
      assert_equal read, counted
    end

    # A failure while the workers count stops and reaps them.
    def test_a_failure_while_the_workers_count_leaves_no_worker_behind
      corpus
      index!
      path = File.join(@dir, "catalog.sqlite3")
      @file_catalog = StoreTestDB::Templates.copy!(from: @catalog, to: Nabu::Store.connect(path))
      counter = counts(catalog: @file_catalog, workers: 3, fork_floor: 0)
      assert_raises(ArgumentError) { counter.document_words(["και"], lang: "grc") { raise ArgumentError, "boom" } }
      assert_raises(Errno::ECHILD) { Process.wait }
    end
  end
end
