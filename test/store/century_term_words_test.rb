# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Nabu::Store::CenturyTermWords — the diachrony of the most frequent
  # index terms counted ahead. Read only while every source's state is
  # the one stamped at the build; the answer is the question-time one.
  class CenturyTermWordsTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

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

    def build!(catalog = @catalog, floor: 1, **)
      Nabu::Store::CenturyTermWords.rebuild!(catalog: catalog, fulltext_path: @fulltext_path, floor: floor,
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

    # The documents placed in no century (Store::CenturyPlacement) are
    # counted ahead under century 0, the question-time "not placed" row:
    # a range over two centuries and a stone the table names.
    def test_the_counted_ahead_answer_places_as_the_question_time_answer
      corpus
      seed("urn:wide", ["καὶ ἐκεῖ καὶ"], 1, 600)
      seed("urn:nabu:edcs:31900114", ["καὶ λίθος"], 101, 200, source: @other)
      seed("urn:both", ["καὶ ὧδε"], 1, 600)
      @catalog[:document_axes].insert(document_id: @catalog[:documents].where(urn: "urn:both").get(:id),
                                      not_before: 350, not_after: 360, precision: "x", axis_source: "hgv")
      index!
      build!
      ahead = answers
      assert_equal asked, ahead
      kai = ahead.first
      assert_equal [2, 3], [kai.unplaced.documents, kai.unplaced.words]
      by_label = kai.buckets.to_h { |bucket| [bucket.label, bucket.documents] }
      assert_equal 2, by_label["1st c. CE"] # urn:d and urn:e, not the papyrus of 1–600
      assert_equal 1, by_label["4th c. CE"]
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

    # The commonest terms are answered from the table under the default
    # tier too (the command line's core tier leaves the printed books
    # out): the rows name their source, so the tier's sources are read
    # and the others left out — the question-time answer, with no count
    # at question time (a tampered row shows).
    def test_a_narrowing_tier_is_answered_from_the_table
      corpus
      index!
      build!
      tiers = %w[core print all].to_h do |tier|
        [tier, Nabu::Query::TierScope.resolve(tier: tier, print_slugs: ["q"])]
      end
      run = lambda do |query, lang, tier|
        century = Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext)
        century.run(query: query, lang: lang, tier: tiers.fetch(tier))
      end
      ahead = QUERIES.product(tiers.keys).map { |(query, lang), tier| run.call(query, lang, tier) }
      @catalog[Nabu::Store::CenturyTermWords::TERMS_TABLE].delete
      asked = QUERIES.product(tiers.keys).map { |(query, lang), tier| run.call(query, lang, tier) }
      assert_equal asked, ahead
      build!
      table = @catalog[Nabu::Store::CenturyTermWords::TABLE]
      table.where(term: "και", same_language: 1, century: -2).update(words: 99)
      assert_equal 99, run.call("καὶ", "grc", "core").buckets.first.words
      assert_equal(["1st c. CE"], run.call("καὶ", "grc", "print").buckets.map(&:label))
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

    # The stamps read the same under any time zone of the reading process:
    # a build in Paris reads current under UTC too (the index refresh
    # time is compared as the wall clock the catalogue stores, no offset).
    # A stamp written by the earlier code (a local time with its offset)
    # reads stale until the next build.
    def test_the_stamps_read_current_under_any_time_zone
      current = -> { Nabu::Store::CenturyTermWords.current?(@catalog) }
      with_zone("UTC") do
        corpus
        index!
        build!
        assert current.call, "built and read under UTC"
      end
      with_zone("Europe/Paris") do
        assert current.call, "built under UTC, read in Paris"
        build!
        assert current.call, "built and read in Paris"
      end
      with_zone("UTC") { assert current.call, "built in Paris, read under UTC" }
      with_zone("America/New_York") { assert current.call }
    end

    # A table stamped by the earlier code (the refresh time as Time#to_s,
    # with the writing process's offset) reads as it always did: current
    # under the zone that wrote it, stale under another, until rebuilt.
    def test_an_earlier_stamp_reads_as_it_did_until_rebuilt
      table = @catalog[Nabu::Store::CenturyTermWords::SOURCES_TABLE]
      with_zone("Europe/Paris") do
        corpus
        index!
        build!
        times = @catalog[:source_aggregates].select_hash(:source_id, :last_index_refresh_at)
        times.each { |id, at| table.where(source_id: id).update(refreshed_at: at.to_s) }
        assert Nabu::Store::CenturyTermWords.current?(@catalog), "current under the zone that wrote it"
      end
      with_zone("UTC") { refute Nabu::Store::CenturyTermWords.current?(@catalog), "stale under another" }
    end

    def with_zone(zone)
      original = ENV.fetch("TZ", nil)
      ENV["TZ"] = zone
      yield
    ensure
      ENV["TZ"] = original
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

    # Without a language, a moved source's languages are counted when
    # asked and every other language is read from the table (a tampered
    # Greek row shows); untampered, the answer is the question-time one.
    def test_without_a_language_only_the_moved_languages_are_counted
      corpus
      akkadian = Nabu::Store::Source.create(slug: "r", name: "R", adapter_class: "T", license_class: "open")
      seed("urn:akk", ["šarru καὶ καὶ", %w[καὶ grc]], -700, -650, language: "akk", source: akkadian)
      seed("urn:akk2", ["šarru καὶ"], 45, 60, language: "akk", source: akkadian)
      index!
      build!
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, akkadian.id)
      assert_equal ["akk"], Nabu::Store::CenturyTermWords.moved_languages(@catalog)
      assert_equal %w[r], Nabu::Store::CenturyTermWords.holders(@catalog, ["akk"])
      kai = lambda do |share: 1.0, **options|
        Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext, moved_share: share)
                            .run(query: "καὶ", **options)
      end
      ahead = kai.call
      ahead_licensed = kai.call(license: "restricted")
      assert_equal ahead, kai.call(share: 0.0), "the whole word's count gives the same answer"
      assert_equal ahead_licensed, kai.call(share: 0.0, license: "restricted")
      assert_equal([["7th c. BCE", 1, 3], ["2nd c. BCE", 1, 3], ["1st c. CE", 3, 5], ["6th c. CE", 2, 3]],
                   ahead.buckets.map { |bucket| [bucket.label, bucket.documents, bucket.words] })

      @catalog[:passages].where(urn: "urn:akk:1").update(withdrawn: true)
      @catalog[Nabu::Store::CenturyTermWords::TABLE].where(term: "και", same_language: 0, century: -2)
                                                    .update(words: 99)
      [1.0, 0.0].each do |share|
        tampered = kai.call(share: share)
        assert_equal 99, tampered.buckets.find { |bucket| bucket.index == -2 }.words, "the Greek rows are the table's"
        assert_equal 1, tampered.buckets.find { |bucket| bucket.index == -7 }.words, "the Akkadian rows are counted now"
      end

      @catalog[:passages].where(urn: "urn:akk:1").update(withdrawn: false)
      assert_equal asked.fetch(1), ahead
      assert_equal asked(license: "restricted").fetch(1), ahead_licensed
    end

    # The rows are kept per source: while one Greek source moved, a Greek
    # question reads every other source's rows from the table (a tampered
    # row shows) and counts the moved source's documents alone;
    # untampered, the answer is the question-time one.
    def test_a_moved_source_is_counted_alone_and_the_rest_read_from_the_table
      corpus
      index!
      build!
      assert Nabu::Store::CenturyTermWords.per_source?(@catalog, "και")
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @other.id)
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "grc")
      ahead = answers
      assert_equal asked, ahead

      @fulltext.disconnect
      index!
      build!
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @other.id)
      @catalog[Nabu::Store::CenturyTermWords::TABLE].where(term: "και", same_language: 1, century: -2)
                                                    .update(words: 99)
      @catalog[Nabu::Store::CenturyTermWords::TABLE].where(term: "και", source_id: @other.id).update(words: 77)
      kai = answers.first
      assert_equal 99, kai.buckets.first.words, "the unmoved source's rows are the table's"
      assert_equal 4, kai.buckets.find { |bucket| bucket.index == 1 }.words, "the moved source is counted now"
    end

    # A table built before the rows named their source is read by
    # language, as before.
    def test_rows_without_a_source_are_read_by_language
      corpus
      index!
      build!
      @catalog[Nabu::Store::CenturyTermWords::TABLE].update(source_id: nil)
      refute Nabu::Store::CenturyTermWords.per_source?(@catalog, "και")
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @other.id)
      assert_equal asked, answers
    end

    # A moved source holding a document of no language cannot be told
    # apart in the rows: the word is counted when asked.
    def test_a_moved_source_with_a_document_of_no_language_is_counted_when_asked
      corpus
      index!
      build!
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      @catalog[:documents].where(urn: "urn:e").update(language: nil)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @other.id)
      assert_nil Nabu::Store::CenturyTermWords.moved_languages(@catalog)
      assert_equal asked.fetch(1), answers.fetch(1)
    end

    # The moved sources' languages are read from the per-source holdings
    # counts: a moved source whose live documents hold the language asked
    # sends the word to the question-time count; one whose only document
    # of it is withdrawn does not.
    def test_the_holdings_counts_say_which_languages_a_moved_source_holds
      corpus
      index!
      build!
      akkadian = Nabu::Store::Source.create(slug: "r", name: "R", adapter_class: "T", license_class: "open")
      seed("urn:akk", ["šarru καὶ"], -700, -650, language: "akk", source: akkadian)
      seed("urn:lat2", ["et et"], 300, 310, language: "lat", source: akkadian)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, akkadian.id)
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "lat")
      assert Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "grc")
      @catalog[:documents].where(urn: "urn:lat2").update(withdrawn: true)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      assert Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "lat")
      assert_equal asked, answers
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

    # A source whose index is behind at the build is left out of the
    # count and stamped as moved: the table answers a language that
    # source never held, and a language it holds is counted when asked —
    # the question-time answer either way.
    def test_a_build_with_a_source_behind_leaves_that_source_to_the_reader
      corpus
      seed("urn:x", ["et et strategus"], 300, 320, language: "lat", source: @other)
      index!
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, @source.id)
      summary = build!
      assert_nil summary.problem
      assert_operator summary.terms, :>, 3
      refute Nabu::Store::CenturyTermWords.current?(@catalog)
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "grc")
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "lat")
      ahead = answers
      assert_equal asked, ahead
    end

    # Only the behind source's language is held off: another source's
    # language keeps answering from the table.
    def test_a_behind_source_without_the_language_keeps_the_table_answering
      corpus
      index!
      akkadian = Nabu::Store::Source.create(slug: "r", name: "R", adapter_class: "T", license_class: "open")
      seed("urn:akk", ["šarru καὶ"], -700, -650, language: "akk", source: akkadian)
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, akkadian.id)
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
      assert_operator build!.terms, :>, 3
      assert Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "grc")
      refute Nabu::Store::CenturyTermWords.answers?(@catalog, lang: "akk")
      assert_equal asked, answers
    end

    # A build that cannot run, or finds no term, leaves the table as it
    # was and says what is missing: as a problem on a catalogue with no
    # rows yet, as a failure (the builder law) where rows were built.
    def test_a_build_that_cannot_count_leaves_the_table_as_it_was
      corpus
      index!
      fresh = build!(floor: 1_000_000)
      assert_match(/no term/, fresh.problem)
      assert_match(/NOT BUILT/, Nabu::Store::CenturyTermWords.report_line(fresh))

      build!
      before = @catalog[Nabu::Store::CenturyTermWords::TABLE].count
      assert_operator before, :>, 0

      none = assert_raises(Nabu::Store::BuilderWrite::EmptyBuild) { build!(floor: 1_000_000) }
      assert_match(/the old rows are kept — no term/, none.message)
      assert_equal before, @catalog[Nabu::Store::CenturyTermWords::TABLE].count

      @catalog[:century_words].delete
      missing = assert_raises(Nabu::Store::BuilderWrite::EmptyBuild) { build! }
      assert_match(/century words/, missing.message)
      assert_equal before, @catalog[Nabu::Store::CenturyTermWords::TABLE].count

      gone = assert_raises(Nabu::Store::BuilderWrite::EmptyBuild) do
        Nabu::Store::CenturyTermWords.rebuild!(catalog: @catalog, fulltext_path: File.join(@dir, "none"))
      end
      assert_match(/full-text index/, gone.message)
      assert_equal before, @catalog[Nabu::Store::CenturyTermWords::TABLE].count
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

    def builder_law_catalog
      corpus
      index!
      @catalog
    end

    def builder_law_build!(db) = build!(db)

    def builder_law_starve!(_db) = FileUtils.rm_f(@fulltext_path)

    def builder_law_rows(db) = db[Nabu::Store::CenturyTermWords::TABLE]
  end
end
