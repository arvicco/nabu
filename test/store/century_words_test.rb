# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Store::CenturyWords (migration 072): the words of the dated library per
  # century, read off the full-text index's document-size record — the
  # denominator of `vocab --by-century`'s rate per million. The rig is the
  # lemma rollup's: real catalog rows, the real Indexer building an on-disk
  # fulltext file the builder attaches.
  class CenturyWordsTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    def setup
      @dir = Dir.mktmpdir("nabu-century-words")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "p", name: "P", adapter_class: "T", license_class: "open")
    end

    def teardown
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    def document(urn, language: "grc", **)
      Nabu::Store::Document.create(source_id: @source.id, urn: urn, title: urn, language: language,
                                   content_sha256: urn, revision: 1, withdrawn: false, **)
    end

    def passage(doc, sequence, text, language: "grc", withdrawn: false)
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{doc.urn}:#{sequence}", sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        content_sha_raw: "#{doc.urn}#{sequence}", revision: 1, withdrawn: withdrawn
      )
    end

    def date(doc, not_before, not_after, **)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                      axis_source: "hgv", **)
    end

    def build!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path)
    end

    def words(century, language: nil)
      ds = @catalog[:century_words].where(century: century)
      ds = ds.where(language: language) if language
      ds.sum(:words).to_i
    end

    def test_counts_the_words_of_each_century_from_the_index
      a = document("urn:a")
      passage(a, 1, "στρατηγὸς ἀγαθὸς")
      passage(a, 2, "ὁ στρατηγὸς λέγει")
      date(a, -113, -113)
      b = document("urn:b")
      passage(b, 1, "νομάρχης")
      date(b, 591, 602)
      summary = build!
      assert_equal 5, words(-2)
      assert_equal 1, words(6)
      assert_equal 6, summary.words
      row = @catalog[:century_words].first(century: -2)
      assert_equal [1, 2, "grc", "grc", "open"],
                   row.values_at(:documents, :passages, :language, :document_language, :license_class)
    end

    # The size record is a varint: one byte to 127 tokens, two to 16,383,
    # three beyond — each decoded to the passage's own count.
    def test_long_passages_decode_their_multibyte_size
      doc = document("urn:long")
      passage(doc, 1, (["λόγος"] * 200).join(" "))
      passage(doc, 2, (["καί"] * 20_000).join(" "))
      date(doc, 150, 150)
      build!
      assert_equal 20_200, words(2)
    end

    # The bucket is the command's: the earliest year (an open start falls
    # back to the end); a document whose two rows fall in two centuries
    # counts in both; two rows in one century count once.
    def test_buckets_by_earliest_year_as_the_command_does
      a = document("urn:a")
      passage(a, 1, "α β")
      date(a, -30, 14)
      date(a, -20, -10)
      b = document("urn:b")
      passage(b, 1, "γ")
      date(b, nil, -257)
      c = document("urn:c")
      passage(c, 1, "δ ε ζ")
      date(c, 120, 130)
      date(c, 310, 320)
      build!
      assert_equal 2, words(-1)
      assert_equal 1, words(-3)
      assert_equal 3, words(2)
      assert_equal 3, words(4)
      assert_equal [-3, -1, 2, 4], @catalog[:century_words].select_order_map(:century).uniq
    end

    # The command's placement (Store::CenturyPlacement): a document whose
    # every row covers more than two centuries, or one the table names,
    # counts its words under century 0 (the "not placed" row) and in no
    # century; a narrow row places a document whatever its wide rows say.
    # A table counted under the earlier rule (no century 0 row while such
    # a document is held) is told apart.
    def test_documents_placed_in_no_century_count_their_words_under_zero
      wide = document("urn:wide")
      passage(wide, 1, "α β γ")
      date(wide, 1, 600)
      stone = document("urn:nabu:edcs:31900114")
      passage(stone, 1, "δ ε")
      date(stone, 101, 200)
      both = document("urn:both")
      passage(both, 1, "ζ")
      date(both, 1, 600)
      date(both, 350, 360)
      build!
      assert_equal 5, words(0)
      assert_equal 1, words(4)
      assert_equal [0, 4], @catalog[:century_words].select_order_map(:century).uniq
      assert Nabu::Store::CenturyWords.placed?(@catalog)
      @catalog[:century_words].where(century: 0).update(century: 1) # as the earlier rule counted
      refute Nabu::Store::CenturyWords.placed?(@catalog)
    end

    # Silver estimates never date a document here; an edition's print year
    # only when nothing else dates the text; withdrawn passages and
    # undated documents add no words.
    def test_reads_only_the_dated_rows_the_command_reads
      silver = document("urn:silver")
      passage(silver, 1, "α")
      date(silver, 400, 400, axis_source: Nabu::Store::SilverDates::AXIS_SOURCE,
                             date_class: Nabu::Store::SilverDates::DATE_CLASS)
      aeneid = document("urn:aen", language: "lat")
      passage(aeneid, 1, "arma uirumque cano", language: "lat")
      passage(aeneid, 2, "troiae qui", language: "lat", withdrawn: true)
      date(aeneid, -70, -19, date_class: "composition")
      date(aeneid, 1881, 1881, date_class: "edition")
      print = document("urn:print", language: "lat")
      passage(print, 1, "praefatio", language: "lat")
      date(print, 1881, 1881, date_class: "edition")
      undated = document("urn:undated")
      passage(undated, 1, "ω")
      build!
      assert_equal 3, words(-1, language: "lat")
      assert_equal 1, words(19, language: "lat")
      assert_equal 0, words(4)
      assert_equal 4, @catalog[:century_words].sum(:words)
    end

    # A Greek passage inside a Latin document keeps its own language; the
    # licence is the document's override when it has one.
    def test_keys_by_passage_language_and_effective_licence
      doc = document("urn:mixed", language: "lat", license_override: "nc")
      passage(doc, 1, "arma uirumque", language: "lat")
      passage(doc, 2, "μῆνιν ἄειδε θεά", language: "grc")
      date(doc, 50, 60)
      build!
      rows = @catalog[:century_words].order(:language).select_map(%i[document_language language license_class words])
      assert_equal [%w[lat grc nc] + [3], %w[lat lat nc] + [2]], rows
    end

    def test_rebuild_is_idempotent
      doc = document("urn:a")
      passage(doc, 1, "α β γ")
      date(doc, 10, 10)
      build!
      first = @catalog[:century_words].all
      build!
      assert_equal first, @catalog[:century_words].all
    end

    # The sync seam: one source's rows are re-derived, the others kept.
    def test_refresh_source_rederives_one_source
      doc = document("urn:a")
      passage(doc, 1, "α β γ")
      date(doc, 10, 10)
      other = Nabu::Store::Source.create(slug: "q", name: "Q", adapter_class: "T", license_class: "open")
      kept = Nabu::Store::Document.create(source_id: other.id, urn: "urn:q", title: "q", language: "grc",
                                          content_sha256: "q", revision: 1, withdrawn: false)
      passage(kept, 1, "δ")
      date(kept, 10, 10)
      build!
      Nabu::Store::Passage.where(document_id: doc.id).update(withdrawn: true)
      summary = Nabu::Store::CenturyWords.refresh_source!(catalog: @catalog, fulltext_path: @fulltext_path,
                                                          slug: "p")
      assert_equal 0, summary.rows
      assert_equal [[other.id, 1]], @catalog[:century_words].select_map(%i[source_id words])
    end

    # No index file: nothing is built on a fresh catalogue, and a built
    # table is kept whole (the builder law below) rather than emptied.
    def test_no_fulltext_file_builds_nothing_and_keeps_a_built_table
      Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: File.join(@dir, "absent.sqlite3"))
      refute Nabu::Store::CenturyWords.built?(@catalog)
      doc = document("urn:a")
      passage(doc, 1, "α β γ")
      date(doc, 10, 10)
      build!
      assert_raises(Nabu::Store::BuilderWrite::EmptyBuild) do
        Nabu::Store::CenturyWords.rebuild!(catalog: @catalog, fulltext_path: File.join(@dir, "absent.sqlite3"))
      end
      assert Nabu::Store::CenturyWords.built?(@catalog)
    end

    def builder_law_catalog
      doc = document("urn:law")
      passage(doc, 1, "α β γ")
      date(doc, 10, 10)
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext)
      fulltext.disconnect
      @catalog
    end

    def builder_law_build!(db) = Nabu::Store::CenturyWords.rebuild!(catalog: db, fulltext_path: @fulltext_path)

    def builder_law_starve!(_db) = FileUtils.rm_f(@fulltext_path)

    def builder_law_rows(db) = db[:century_words]
  end
end
