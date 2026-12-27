# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # The entity card's snippets (Query::NameForms::SnippetFinder) on
  # passages whose search form the catalog stores as a sentinel — "" when
  # the form is the text itself, "\u0001" when it is the text in ASCII
  # lower case (Store::Loader#stored_normalized). The finder is handed the
  # search form the index reads (passages.text_search), so it places the
  # name from the form instead of folding the passage word by word; the
  # snippet is the one the word-by-word walk gives.
  class NameFormsSnippetTest < Minitest::Test
    include StoreTestDB

    LEAD = "The king of the Lydians in those days, who ruled over many peoples west of the river Halys, " \
           "was rich beyond all others and proud of it. "

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "eng", name: "eng", adapter_class: "T", license_class: "open")
      @document = Nabu::Store::Document.create(source_id: source.id, urn: "urn:x:eng", title: "Histories",
                                               language: "eng", content_sha256: "x", revision: 1)
      @sequence = 0
    end

    def teardown
      @fulltext.disconnect
    end

    # +stored+: what the catalog keeps in text_normalized for +text+.
    def passage(text, stored:)
      @sequence += 1
      Nabu::Store::Passage.create(
        document_id: @document.id, urn: "urn:x:eng:#{@sequence}", sequence: @sequence, language: "eng",
        text: text, text_normalized: stored, content_sha_raw: "x#{@sequence}", revision: 1
      )
    end

    def run_query
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext).run(["Croesus"], limit: 50)
    end

    # The snippet the word-by-word walk places (no search form handed in).
    def walked(text, forms)
      Nabu::Query::NameForms::SnippetFinder.new(forms).snippet(text, "eng")
    end

    def folds_during
      folded = Hash.new(0)
      original = Nabu::Normalize.method(:search_form)
      Nabu::Normalize.singleton_class.send(:define_method, :search_form) do |text, **options|
        folded[text] += 1
        original.call(text, **options)
      end
      begin
        yield
      ensure
        Nabu::Normalize.singleton_class.send(:define_method, :search_form, original)
      end
      folded
    end

    def test_a_sentinel_passage_gets_the_walked_snippet_without_the_walk
      lower = passage("#{LEAD * 3}Then Croesus sent to Delphi.", stored: "\u0001")
      same = passage("#{(LEAD * 3).downcase}then croesus sent to delphi.", stored: "")
      result = nil
      folded = folds_during { result = run_query }
      hits = result.hits.to_h { |hit| [hit.urn, hit.text] }

      assert_equal walked(lower.text, result.forms), hits.fetch(lower.urn)
      assert_equal walked(same.text, result.forms), hits.fetch(same.urn)
      assert_includes hits.fetch(lower.urn), "Croesus sent to Delphi"
      assert_equal 0, folded["Lydians"] + folded["lydians"], "no word before the name is folded"
    end

    # A book-length passage with the name near its end.
    def test_a_long_sentinel_passage_is_placed_from_its_search_form
      long = passage("#{LEAD * 400}At last Croesus crossed the Halys.", stored: "\u0001")
      result = nil
      folded = folds_during { result = run_query }

      assert_equal walked(long.text, result.forms), result.hits.first.text
      assert_operator folded.size, :<=, 3, "a handful of words folded, not the book"
    end

    # Snippets placed in forked shares are the snippets placed here, in
    # the same order.
    def test_snippets_placed_in_workers_are_the_same_snippets
      20.times do |i|
        passage("#{LEAD * (i % 5)}Croesus #{i} reigned.", stored: "\u0001")
        passage("#{(LEAD * (i % 3)).downcase}croesus #{i} fell.", stored: "")
        passage("No name here #{i}.", stored: "\u0001")
      end
      passage("#{LEAD * 50}Croesus at the end.", stored: "\u0001")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      here = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext).run(["Croesus"], limit: 100)
      forked = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext, snippet_workers: 3,
                                          snippet_fork_floor: 0)
      shares = forked.send(:snippet_shares, Array.new(10) { ["u", "x" * 100, "eng", ""] })

      assert_equal 3, shares.size
      assert_equal here, forked.run(["Croesus"], limit: 100)
      assert_equal 41, here.hits.size
    end

    # The visible rows read in forked shares, on a catalog on disk, give
    # the same card.
    def test_visible_rows_read_in_workers_give_the_same_card
      12.times { |i| passage("#{LEAD * (i % 4)}Croesus #{i}.", stored: "\u0001") }
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      here = Nabu::Query::NameForms.new(catalog: @catalog, fulltext: @fulltext).run(["Croesus"], limit: 100)
      path = File.join(Dir.mktmpdir("nabu-name-forms"), "catalog.sqlite3")
      file_catalog = StoreTestDB::Templates.copy!(from: @catalog, to: Nabu::Store.connect(path))
      forked = Nabu::Query::NameForms.new(catalog: file_catalog, fulltext: @fulltext, snippet_workers: 3,
                                          snippet_fork_floor: 0, visible_fork_floor: 0)
      assert_equal 3, forked.send(:visible_shares, (1..12).to_a).size
      assert_equal here, forked.run(["Croesus"], limit: 100)
    ensure
      file_catalog&.disconnect
      FileUtils.rm_rf(File.dirname(path)) if path
    end

    # A passage that holds no listed form as a word in its stored glyphs
    # opens at its start either way.
    def test_a_sentinel_passage_without_the_name_as_a_word_opens_at_its_start
      text = "#{LEAD}CROESUS-like rulers"
      plain = passage(text, stored: "\u0001")
      result = run_query
      hit = result.hits.find { |h| h.urn == plain.urn }

      assert_equal walked(text, result.forms), hit.text if hit
    end
  end
end
