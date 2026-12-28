# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Query::WordScope over Store::SourceWords: a language scope's size read
  # exactly from the prepared table, copies of one text counted once, and
  # the words shown as written — and, before the table is built, the
  # answers it gave before (every copy counted, the size as read).
  class WordScopeCopiesTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-word-copies")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @scopes = []
      @sequence = 0
    end

    def teardown
      @scopes.each(&:close)
      @fulltext&.disconnect
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    def source(slug)
      Nabu::Store::Source.find(slug: slug) ||
        Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T", license_class: "open")
    end

    def document(slug, urn, texts)
      doc = Nabu::Store::Document.create(source_id: source(slug).id, urn: urn, title: urn, language: "lat",
                                         content_sha256: urn, revision: 1, withdrawn: false)
      texts.each do |text|
        @sequence += 1
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:#{@sequence}", sequence: @sequence,
                                    language: "lat", text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                    content_sha_raw: urn + @sequence.to_s, revision: 1, withdrawn: false)
      end
      doc
    end

    # The Aeneid's opening in source one and again in source two (one
    # work, two editions), and a text of source two's own.
    def seed
      one = document("one", "urn:one:aen", ["Arma uirumque cano", "Troiae qui primus ab oris"])
      two = document("two", "urn:two:aen", ["arma uirumque cano", "Troiae qui primus ab oris"])
      document("two", "urn:two:gal", ["Gallia est omnis diuisa"])
      work = @catalog[:works].insert(key: "aen", title: "Aeneid", language: "lat", identifiers: "[]", names: "[]",
                                     documents: 2)
      [one, two].each do |doc|
        @catalog[:work_documents].insert(work_id: work, document_id: doc.id, role: "edition", basis: "t")
      end
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      counts = @catalog[:sources].select_map(:id).to_h do |id|
        docs = @catalog[:documents].where(source_id: id)
        [id, [docs.count, @catalog[:passages].where(document_id: docs.select(:id)).count]]
      end
      Nabu::Store::SourceAggregates.set_counts!(@catalog, counts)
      Nabu::Store::SourceAggregates.index_rebuilt!(@catalog)
      Nabu::Store::TierRuns.rebuild!(catalog: @catalog)
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
    end

    def build!
      Nabu::Store::SourceWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path, precedence: [])
      Nabu::Query::WordScope.forget!
    end

    def scope(**)
      Nabu::Query::WordScope.new(catalog: @catalog, fulltext: @fulltext, **).tap { |made| @scopes << made }
    end

    def test_before_the_table_is_built_every_copy_counts
      seed
      latin = scope(lang: "lat")
      refute_predicate latin, :copies?
      assert_equal 5, latin.passage_count.value
      assert_equal 2, latin.term_count("arma").value
      assert_equal Nabu::Query::WordScope::Count.new(value: 20, exact: true), latin.size
      assert_match(/counted in each of them/, latin.copies_note)
    end

    def test_a_language_scope_counts_each_text_once
      seed
      build!
      latin = scope(lang: "lat")
      assert_predicate latin, :copies?
      assert_equal 3, latin.passage_count.value
      assert_equal 1, latin.term_count("arma").value
      assert_equal 1, latin.term_ids("troiae").size
      assert_equal 1, latin.term_passage_count("arma")
      assert_equal Nabu::Query::WordScope::Count.new(value: 12, exact: true), latin.size
      assert_equal 3, latin.sample(10, seed: 1).size
      assert_match(/\A2 passages that copy a text the scope holds already/, latin.copies_note)
      freq = Nabu::Query::WordFreq.new.words(latin)
      arma = freq.rows.find { |row| row.token == "arma" }
      assert_equal 1, arma.count
      assert_equal 12, freq.read_words
    end

    # A scope naming a source reads every passage of it.
    def test_a_source_scope_reads_its_copies
      seed
      build!
      two = scope(lang: "lat", source: "two")
      refute_predicate two, :copies?
      assert_equal 1, two.term_count("arma").value
      assert_equal Nabu::Query::WordScope::Count.new(value: 12, exact: true), two.size
      assert_match(/named holding/, two.copies_note)
    end

    # A source whose index moved since the build is read as it stands.
    def test_a_moved_source_is_read_with_its_copies
      seed
      build!
      Nabu::Store::SourceAggregates.mark_behind!(@catalog, source("two").id)
      latin = scope(lang: "lat")
      assert_equal 5, latin.passage_count.value
      assert_equal 2, latin.term_count("arma").value
    end

    # A copy of a text held outside the scope's tier stays counted.
    def test_a_copy_of_a_text_outside_the_tier_is_kept
      seed
      build!
      tier = Nabu::Query::TierScope::Scope.new(tier: "core", filters: { exclude_sources: ["one"] })
      latin = scope(lang: "lat", tier_scope: tier)
      assert_equal 1, latin.term_count("arma").value
      assert_equal 3, latin.passage_count.value
      assert_equal Nabu::Query::WordScope::Count.new(value: 12, exact: true), latin.size
    end

    # Words are shown as written: the commonest spelling in the passages
    # read, the folded token beside it.
    def test_words_are_shown_as_written
      seed
      build!
      rows = Nabu::Query::WordFreq.new.words(scope(lang: "lat")).rows
      troiae = rows.find { |row| row.token == "troiae" }
      assert_equal "Troiae", troiae.word
      gallia = rows.find { |row| row.token == "gallia" }
      assert_equal "Gallia", gallia.word
    end
  end
end
