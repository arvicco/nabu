# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Nabu::Store::CenturyTermWords — the diachrony of the most frequent
  # index terms counted ahead. Read only while every source's state is
  # the one stamped at the build; the answer is the question-time one.
  class CenturyTermWordsTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-century-terms")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
      @other = Nabu::Store::Source.create(slug: "q", name: "Q", adapter_class: "T", license_class: "restricted")
    end

    def teardown
      @fulltext&.disconnect
      @file_catalog&.disconnect
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    def seed(urn, texts, not_before, not_after, language: "grc", source: @source)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                         content_sha256: urn, revision: 1, withdrawn: false)
      Array(texts).each_with_index do |entry, i|
        text, lang = entry.is_a?(Array) ? entry : [entry, language]
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{urn}:#{i + 1}", sequence: i + 1, language: lang,
          text: text, text_normalized: Nabu::Normalize.search_form(text, language: lang),
          content_sha_raw: "#{urn}#{i}", revision: 1, withdrawn: false
        )
      end
      return unless not_before || not_after

      @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                      precision: "x", axis_source: "hgv")
    end

    def corpus
      seed("urn:a", ["ὁ στρατηγὸς καὶ οἱ στρατηγοὶ καὶ", "στρατηγία μεγάλη καὶ"], -113, -113)
      seed("urn:b", ["στρατηγὸς κακός", ["et καὶ strategus", "lat"], "τέλος καὶ"], 591, 602)
      seed("urn:d", ["καὶ μόνον"], 40, 60)
      seed("urn:e", ["καὶ ἔτι", "καὶ πάλιν καὶ"], 45, 170, source: @other)
      seed("urn:u", ["καὶ undated"], nil, nil)
      seed("urn:lat", ["strategus et bonus", ["καὶ γάρ", "grc"]], 550, 560, language: "lat")
    end

    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      counts = [@source, @other].to_h do |source|
        docs = @catalog[:documents].where(source_id: source.id)
        [source.id, [docs.count, @catalog[:passages].where(document_id: docs.select(:id)).count]]
      end
      Nabu::Store::SourceAggregates.set_counts!(@catalog, counts)
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
    end

    def build!(catalog = @catalog, **)
      Nabu::Store::CenturyTermWords.rebuild!(catalog: catalog, fulltext_path: @fulltext_path, floor: 1,
                                             sample_step: 1, **)
    end

    QUERIES = [%w[καὶ grc], ["καὶ", nil], %w[καὶ lat], %w[et lat], ["et", nil],
               %w[στρατηγος grc]].freeze

    def answers(catalog = @catalog, license: nil)
      century = Nabu::Query::Century.new(catalog: catalog, fulltext: @fulltext)
      QUERIES.map { |query, lang| century.run(query: query, lang: lang, license: license) }
    end

    # The question-time answer: no term counted ahead.
    def asked(catalog = @catalog, license: nil)
      catalog[Nabu::Store::CenturyTermWords::TERMS_TABLE].delete
      answers(catalog, license: license)
    end

    def test_the_counted_ahead_answer_is_the_question_time_answer
      corpus
      index!
      summary = build!
      assert_operator summary.terms, :>, 3
      assert Nabu::Store::CenturyTermWords.current?(@catalog)
      ahead = answers
      ahead_licensed = answers(license: "restricted")
      assert_equal asked, ahead
      assert_equal asked(license: "restricted"), ahead_licensed
      kai = ahead.first
      assert_equal([["2nd c. BCE", 1, 3], ["1st c. CE", 2, 4], ["6th c. CE", 1, 1]],
                   kai.buckets.map { |bucket| [bucket.label, bucket.documents, bucket.words] })
      assert_equal [4, 2], [kai.total_documents, kai.multi_century]
    end

    # The table is what answers while it is current (a tampered row shows).
    def test_the_table_answers_while_current
      corpus
      index!
      build!
      @catalog[Nabu::Store::CenturyTermWords::TABLE].where(term: "και", same_language: 1, century: -2)
                                                    .update(words: 99)
      assert_equal 99, answers.first.buckets.first.words
    end

    # A sync that changes nothing re-derives the same century words and
    # leaves the index alone: still current. One that moves a source's
    # index stales the table, and the question-time count answers.
    def test_staleness_follows_the_sources_index_and_dates
      corpus
      index!
      build!
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      assert Nabu::Store::CenturyTermWords.current?(@catalog)

      @catalog[:passages].where(urn: "urn:d:1").update(withdrawn: true)
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @source.id)
      refute Nabu::Store::CenturyTermWords.current?(@catalog)
      stale = answers
      assert_equal asked, stale
      assert_equal 1, stale.first.buckets[1].documents, "the withdrawn passage is gone from the answer"
    end

    def test_a_date_change_stales_the_table
      corpus
      index!
      build!
      @catalog[:document_axes].where(document_id: @catalog[:documents].where(urn: "urn:d").get(:id))
                              .update(not_before: 140, not_after: 160)
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      refute Nabu::Store::CenturyTermWords.current?(@catalog)
    end

    # A source loaded after the build that holds no document of the
    # language asked cannot change that answer: the table still answers
    # (a tampered row shows), and the answer is the question-time one.
    # Without a language it could, so the word is counted when asked.
    def test_a_stale_source_without_the_language_leaves_the_table_answering
      corpus
      index!
      build!
      akkadian = Nabu::Store::Source.create(slug: "r", name: "R", adapter_class: "T", license_class: "open")
      seed("urn:akk", ["šarru καὶ"], -700, -650, language: "akk", source: akkadian)
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, akkadian.id)
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      refute Nabu::Store::CenturyTermWords.current?(@catalog)
      assert Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "grc")
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "akk")
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: nil)
      ahead = answers
      assert_equal asked, ahead

      @fulltext.disconnect
      index!
      build!
      @catalog[:passages].where(urn: "urn:akk:1").update(withdrawn: true)
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, akkadian.id)
      @catalog[Nabu::Store::CenturyTermWords::TABLE].where(term: "και", same_language: 1, century: -2)
                                                    .update(words: 99)
      assert_equal 99, answers.first.buckets.first.words, "the table answers the Greek question"
    end

    # A stale source that holds documents of the language asked can change
    # the answer: the word is counted when asked, with the same answer.
    def test_a_stale_source_with_the_language_is_counted_when_asked
      corpus
      index!
      build!
      @catalog[:passages].where(urn: "urn:e:2").update(withdrawn: true)
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @other.id)
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "grc")
      stale = answers
      assert_equal asked, stale
      assert_equal 2, stale.first.buckets[1].words, "the withdrawn passage's words are gone"
    end

    # A stamp written before the stamps named their languages names none:
    # any stale source then sends the word to the question-time count.
    def test_a_stamp_without_languages_answers_only_while_current
      corpus
      index!
      build!
      table = @catalog[Nabu::Store::CenturyTermWords::SOURCES_TABLE]
      table.all.each do |row|
        table.where(source_id: row[:source_id]).update(century_words: row[:century_words].split("|").first)
      end
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @other.id)
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "lat")
    end

    def test_a_build_with_a_source_behind_counts_nothing
      corpus
      index!
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @other.id)
      assert_equal 0, build!.terms
      refute Nabu::Store::CenturyTermWords.current?(@catalog)
    end

    # Forked counting writes the rows one process writes.
    def test_forked_counting_writes_the_same_rows
      corpus
      index!
      build!(workers: 1)
      rows = @catalog[Nabu::Store::CenturyTermWords::TABLE].order(:term, :same_language, :century,
                                                                  :document_language, :license_class).all
      path = File.join(@dir, "catalog.sqlite3")
      @file_catalog = StoreTestDB::Templates.copy!(from: @catalog, to: Nabu::Store.connect(path))
      build!(@file_catalog, workers: 3)
      forked = @file_catalog[Nabu::Store::CenturyTermWords::TABLE].order(:term, :same_language, :century,
                                                                         :document_language, :license_class).all
      assert_equal rows, forked
      assert_equal answers, answers(@file_catalog)
    end
  end
end
