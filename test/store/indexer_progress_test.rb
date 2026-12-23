# frozen_string_literal: true

require "test_helper"

module Store
  # What the full index rebuild (Nabu::Store::Indexer.rebuild!) says while
  # it runs: the passage pass names each source as its first row is
  # written, and every sub-stage after the passages announces itself by
  # name and position. A rebuild once printed a run of merge lines that
  # named no source and no stage; these lines are what a reader follows.
  class IndexerProgressTest < Minitest::Test
    include StoreTestDB

    Indexer = Nabu::Store::Indexer

    Spy = Struct.new(:stages, :ticks) do
      def stage(label, **) = (self.stages ||= []) << label
      def load_tick(count, _errored) = (self.ticks ||= []) << count
    end

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def seed(slug, passages)
      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
      document = Nabu::Store::Document.create(source_id: source.id, urn: "urn:d:#{slug}", title: "t", language: "grc",
                                              content_sha256: "x", revision: 1, withdrawn: false)
      passages.times do |i|
        Nabu::Store::Passage.create(document_id: document.id, urn: "urn:d:#{slug}:#{i}", sequence: i, language: "grc",
                                    text: "w#{i}", text_normalized: "w#{i}", content_sha_raw: "x", revision: 1,
                                    withdrawn: false, annotations_json: "{}")
      end
    end

    def rebuild_stages(narrate: true)
      spy = Spy.new
      Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, progress: spy, narrate: narrate)
      spy.stages.to_a
    end

    def test_a_quiet_build_names_nothing
      seed("first", 2)

      assert_empty rebuild_stages(narrate: false).grep(/\Afulltext index — /),
                   "a sync's first build of the index keeps its one stage line"
    end

    def test_the_passage_pass_names_each_source_where_its_rows_begin
      seed("first", 3)
      seed("empty", 0)
      seed("second", 2)

      named = rebuild_stages.grep(/\Afulltext index — passages of /)
      assert_equal ["fulltext index — passages of first, from passage 1",
                    "fulltext index — passages of second, from passage 4"], named,
                   "one line per source with passages, in the order the pass writes them"
    end

    def test_a_source_change_inside_one_batch_still_gets_its_line
      seed("first", 2)
      seed("second", 2)
      spy = Spy.new
      rows = Indexer.send(:live_passages, @catalog).all
      Indexer.create_lemma_table(@fulltext) unless @fulltext.table_exists?(Indexer::LEMMA_TABLE)
      @fulltext.run(Indexer::CREATE_TABLE) unless @fulltext.table_exists?(Indexer::TABLE)
      Indexer.insert_passage_batches(@fulltext, rows, {}, Indexer.source_slugs(@catalog), progress: spy,
                                                                                          name_sources: true)

      assert_equal ["fulltext index — passages of first, from passage 1",
                    "fulltext index — passages of second, from passage 3"], spy.stages
    end

    def test_a_slice_refresh_names_no_source
      seed("first", 2)
      rows = Indexer.send(:live_passages, @catalog).all
      Indexer.create_lemma_table(@fulltext)
      @fulltext.run(Indexer::CREATE_TABLE)
      spy = Spy.new
      Indexer.insert_passage_batches(@fulltext, rows, {}, Indexer.source_slugs(@catalog), progress: spy)

      assert_nil spy.stages, "naming is the full pass's (the sync's slice announces its own source)"
    end

    def test_each_sub_stage_after_the_passages_announces_itself_with_its_position
      seed("first", 2)

      after = rebuild_stages.grep(/\Afulltext index — after the passages/)
      total = Indexer::AFTER_PASSAGES.size
      assert_equal Indexer::AFTER_PASSAGES.each_with_index.map { |name, i|
        "fulltext index — after the passages, step #{i + 1} of #{total}: #{name}"
      }, after
      assert_includes Indexer::AFTER_PASSAGES, "lemma frequencies"
      assert_includes Indexer::AFTER_PASSAGES, "meaning lane"
    end
  end
end
