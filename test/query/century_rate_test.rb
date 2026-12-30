# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # The rate per million words of `vocab --by-century`: the matching words
  # of each century (the index's per-token record) over the century's
  # words (Store::CenturyWords). The rig: real catalog rows, the real
  # Indexer into an on-disk fulltext file, the real builder.
  class CenturyRateTest < Minitest::Test
    include StoreTestDB

    def setup
      @dir = Dir.mktmpdir("nabu-century-rate")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
    end

    def teardown
      @fulltext&.disconnect
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    def seed(urn, texts, not_before, not_after, language: "grc", place: nil)
      doc = Nabu::Store::Document.create(source_id: @source.id, urn: urn, title: urn, language: language,
                                         content_sha256: urn, revision: 1, withdrawn: false)
      Array(texts).each_with_index do |text, i|
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: "#{urn}:#{i + 1}", sequence: i + 1, language: language,
          text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
          content_sha_raw: "#{urn}#{i}", revision: 1, withdrawn: false
        )
      end
      @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                      precision: "x", place_name: place, axis_source: "hgv")
    end

    def index!(build: true)
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path) if build
      @fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
    end

    def run_century(**)
      Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext).run(**)
    end

    def corpus
      seed("urn:a", ["ὁ στρατηγὸς καὶ οἱ στρατηγοὶ", "στρατηγία μεγάλη"], -113, -113)
      seed("urn:b", ["στρατηγὸς κακός", "ἄλλος λόγος ἐνθάδε", "τέλος"], 591, 602)
      seed("urn:c", ["νομάρχης ἀγαθός"], 520, 540)
      seed("urn:lat", ["strategus bonus"], 550, 560, language: "lat")
    end

    # A prefix counts every word it begins, a repeat counted each time;
    # rate × denominator gives the count back.
    def test_a_prefix_counts_every_matching_word_per_million
      corpus
      index!
      result = run_century(query: "στρατηγ*", lang: "grc")
      assert_equal :given, result.rate
      assert_equal ["στρατηγ*"], result.terms
      bce, ce = result.buckets
      assert_equal ["2nd c. BCE", 1, 3, 7], [bce.label, bce.documents, bce.words, bce.denominator]
      assert_equal ["6th c. CE", 1, 1, 8], [ce.label, ce.documents, ce.words, ce.denominator]
      assert_in_delta 3 / 7.0 * 1_000_000, bce.per_million, 0.001
      result.buckets.each { |bucket| assert_equal bucket.words, (bucket.per_million * bucket.denominator / 1e6).round }
    end

    # Under a tier the rate divides by the words of that tier's DATED
    # documents of the century: an undated document of the tier, and the
    # other tier's dated words, stay out of the denominator.
    def test_a_tiers_rate_divides_by_the_words_of_its_dated_documents
      corpus
      books = Nabu::Store::Source.create(slug: "books", name: "B", adapter_class: "T", license_class: "open")
      dated = Nabu::Store::Document.create(source_id: books.id, urn: "urn:book", title: "b", language: "grc",
                                           content_sha256: "b", revision: 1, withdrawn: false)
      undated = Nabu::Store::Document.create(source_id: books.id, urn: "urn:undated", title: "u", language: "grc",
                                             content_sha256: "u", revision: 1, withdrawn: false)
      [[dated, "στρατηγὸς ἐν βιβλίῳ"], [undated, "στρατηγὸς καὶ ἄλλα πολλὰ ῥήματα ἐνθάδε"]].each do |doc, text|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:1", sequence: 1, language: "grc", text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
                                    content_sha_raw: doc.urn, revision: 1, withdrawn: false)
      end
      @catalog[:document_axes].insert(document_id: dated.id, not_before: 1620, not_after: 1620, precision: "x",
                                      axis_source: "hgv")
      index!
      print = Nabu::Query::TierScope.resolve(tier: "print", print_slugs: %w[books])
      buckets = run_century(query: "στρατηγ*", lang: "grc", tier: print).buckets
      assert_equal [["17th c. CE", 1, 1, 3]], buckets.map { |b| [b.label, b.documents, b.words, b.denominator] },
                   "the dated book's three words, not the undated one's seven"
      core = Nabu::Query::TierScope.resolve(tier: "core", print_slugs: %w[books])
      assert_equal [7, 8], run_century(query: "στρατηγ*", lang: "grc", tier: core).buckets.map(&:denominator),
                   "the core's own dated words, the book left out"
    end

    # A bare word is the whole word only — as the index matches it.
    def test_a_bare_word_counts_that_word_only
      corpus
      index!
      result = run_century(query: "στρατηγος", lang: "grc")
      assert_equal([["2nd c. BCE", 1], ["6th c. CE", 1]], result.buckets.map { |b| [b.label, b.words] })
    end

    # Without --lang the denominator is every language's words; the Latin
    # document adds its two words to the 6th century.
    def test_without_a_language_the_denominator_is_every_language
      corpus
      index!
      ce = run_century(query: "στρατηγ*").buckets.last
      assert_equal 10, ce.denominator
    end

    # A word the index stores folded (final ς as σ) is counted as the index
    # stores it: the folded token, in grouped SQL (the counted path), the
    # same words the passages hold.
    def test_a_word_is_counted_as_the_index_stores_it
      corpus
      index!
      counted = []
      spy = Module.new do
        define_method(:document_words) do |terms, **options, &block|
          super(terms, **options, &block).tap { |words| counted << [terms, words] }
        end
      end
      Nabu::Query::CenturyCounts.prepend(spy)
      result = run_century(query: "λόγος", lang: "grc")
      assert_equal ["λογοσ"], result.terms
      assert_equal([["6th c. CE", 1, 1]], result.buckets.map { |b| [b.label, b.documents, b.words] })
      assert_equal [["λογοσ"]], counted.map(&:first)
      refute_nil counted.first.last, "the counted path answers"
    ensure
      spy&.send(:remove_method, :document_words)
    end

    def test_a_phrase_carries_no_rate
      corpus
      index!
      result = run_century(query: "στρατηγος κακος", lang: "grc")
      assert_equal :phrase, result.rate
      assert_equal ["6th c. CE"], result.buckets.map(&:label)
      assert_nil result.buckets.first.per_million
    end

    def test_unbuilt_counts_are_said_and_nothing_is_scanned
      corpus
      index!(build: false)
      result = run_century(query: "στρατηγ*", lang: "grc")
      assert_equal :unbuilt, result.rate
      assert_equal 2, result.buckets.size
      assert(result.buckets.all? { |bucket| bucket.words.nil? && bucket.per_million.nil? })
    end

    # Both sides of the rate follow one placement rule: a papyrus dated
    # over six centuries adds neither its words nor its denominator to the
    # first century, and its row of its own carries both. Every matching
    # word is counted once, in a century or in that row.
    def test_a_document_placed_in_no_century_leaves_both_sides_of_the_rate
      corpus
      seed("urn:wide", ["στρατηγὸς στρατηγὸς ἐκεῖ"], 1, 600)
      index!
      result = run_century(query: "στρατηγ*", lang: "grc")
      assert_equal :given, result.rate
      assert_equal(["2nd c. BCE", "6th c. CE"], result.buckets.map(&:label))
      assert_equal [3, 7], [result.buckets.first.words, result.buckets.first.denominator]
      assert_equal [1, 8], [result.buckets.last.words, result.buckets.last.denominator]
      unplaced = result.unplaced
      assert_equal ["not placed in a century", 1, 2, 3],
                   [unplaced.label, unplaced.documents, unplaced.words, unplaced.denominator]
      assert_equal 6, result.words
      assert_equal 3, result.total_documents
    end

    # Word counts made under the earlier rule (every range in its earliest
    # century) would divide by another count: no rate, said plainly, until
    # the words are counted again.
    def test_words_counted_under_the_earlier_rule_give_no_rate
      corpus
      seed("urn:wide", ["στρατηγὸς ἐκεῖ"], 1, 600)
      index!
      @catalog[:century_words].where(century: 0).update(century: 1)
      result = run_century(query: "στρατηγ*", lang: "grc")
      assert_equal :earlier, result.rate
      assert(result.rows.all? { |bucket| bucket.per_million.nil? })
      assert_equal 1, result.unplaced.documents
    end

    def test_a_place_filter_carries_no_rate
      corpus
      index!
      assert_equal :place, run_century(query: "στρατηγ*", place: "x%").rate
    end

    # A window that cuts a century leaves that century without a rate; a
    # century wholly inside keeps it.
    def test_a_window_rates_only_the_centuries_it_holds_whole
      corpus
      index!
      result = run_century(query: "στρατηγ*", lang: "grc", from: -150, to: 700)
      bce, ce = result.buckets
      assert_nil bce.per_million
      assert_equal 3, bce.words
      refute_nil ce.per_million
    end
  end
end
