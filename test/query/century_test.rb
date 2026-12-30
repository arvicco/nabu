# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Century (P15-2, `vocab --by-century`): the diachronic histogram
  # over the timeline. Catalog is a fresh in-memory store; the fulltext
  # index is rebuilt with the real Indexer so the "plot this word" path is
  # exercised end to end.
  class CenturyTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(
        slug: "p", name: "P", adapter_class: "T", license_class: "open"
      )
    end

    def teardown
      @fulltext.disconnect
    end

    def seed(urn, text, not_before, not_after, place: nil, language: "grc")
      doc = Nabu::Store::Document.create(
        source_id: @source.id, urn: urn, title: urn, language: language,
        content_sha256: urn, revision: 1, withdrawn: false
      )
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{urn}:1", sequence: 1, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        content_sha_raw: "#{urn}p", revision: 1, withdrawn: false
      )
      @catalog[:document_axes].insert(
        document_id: doc.id, not_before: not_before, not_after: not_after,
        precision: "x", place_name: place, axis_source: "hgv"
      )
    end

    def run_century(**)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::Query::Century.new(catalog: @catalog, fulltext: @fulltext).run(**)
    end

    def test_buckets_the_dated_corpus_in_chronological_order
      seed("urn:a", "στρατηγος", -113, -113)
      seed("urn:b", "στρατηγος", 591, 602) # spans 6th–7th c.
      seed("urn:c", "στρατηγος", -30, 14)  # spans 1c BCE–1c CE
      result = run_century
      assert_equal ["2nd c. BCE", "1st c. BCE", "6th c. CE"], result.buckets.map(&:label)
      assert_equal [1, 1, 1], result.buckets.map(&:documents)
      assert_equal 3, result.total_documents
      assert_equal 2, result.multi_century # b (591–602) and c (-30–14) each span two centuries
    end

    # A print edition's year buckets only a document nothing else dates: the
    # Aeneid counts once, in the 1st century BCE, never again in 1881.
    def test_an_edition_year_buckets_only_a_document_nothing_else_dates
      seed("urn:aen", "arma", -70, -19)
      aeneid = @catalog[:documents].where(urn: "urn:aen").get(:id)
      @catalog[:document_axes].where(document_id: aeneid).update(date_class: "composition")
      @catalog[:document_axes].insert(document_id: aeneid, not_before: 1881, not_after: 1881,
                                      axis_source: "perseus-latin", date_class: "edition")
      seed("urn:print", "arma", 1881, 1881)
      print = @catalog[:documents].where(urn: "urn:print").get(:id)
      @catalog[:document_axes].where(document_id: print).update(date_class: "edition")
      result = run_century
      assert_equal([["1st c. BCE", 1], ["19th c. CE", 1]], result.buckets.map { |b| [b.label, b.documents] })
      assert_equal 2, result.total_documents
    end

    # P122-1: the diachrony is upstream dates only — a silver estimate
    # never adds a bucket or a document.
    def test_silver_estimates_never_enter_the_histogram
      seed("urn:a", "στρατηγος", -113, -113)
      seed("urn:b", "στρατηγος", 591, 602)
      @catalog[:document_axes].where(document_id: @catalog[:documents].where(urn: "urn:b").get(:id))
                              .update(axis_source: Nabu::Store::SilverDates::AXIS_SOURCE,
                                      date_class: Nabu::Store::SilverDates::DATE_CLASS)
      result = run_century
      assert_equal ["2nd c. BCE"], result.buckets.map(&:label)
      assert_equal 1, result.total_documents
    end

    def test_text_query_plots_a_word_across_centuries
      seed("urn:a", "στρατηγος αγαθος", -113, -113)
      seed("urn:b", "νομαρχης", 591, 602)
      result = run_century(query: "στρατηγος")
      assert_equal ["2nd c. BCE"], result.buckets.map(&:label)
      assert_equal "στρατηγος", result.query
    end

    def test_from_to_filter_scopes_the_histogram
      seed("urn:a", "x", -113, -113)
      seed("urn:b", "x", 591, 602)
      result = run_century(from: 500)
      assert_equal ["6th c. CE"], result.buckets.map(&:label)
    end

    def test_place_filter_scopes_the_histogram
      seed("urn:a", "x", -113, -113, place: "Oxyrhynchus")
      seed("urn:b", "x", 591, 602, place: "Arsinoites")
      result = run_century(place: "oxyrhynch%")
      assert_equal ["2nd c. BCE"], result.buckets.map(&:label)
      assert_equal 1, result.total_documents
    end

    def test_open_ended_row_buckets_by_its_known_bound
      seed("urn:a", "x", nil, -257) # notAfter-only → buckets by not_after
      result = run_century
      assert_equal ["3rd c. BCE"], result.buckets.map(&:label)
    end

    # The window reads an open-ended row at its known bound (the shared
    # CatalogJoin.window_match rule): "not after 325 CE" never answers a
    # 500–300 BCE window, and "not before 1500" never a window from 1600.
    def test_open_ended_rows_answer_only_a_window_reaching_their_known_bound
      seed("urn:pg", "x", nil, 325)
      seed("urn:hum", "x", 1500, nil)
      assert_empty run_century(from: -500, to: -300).buckets
      assert_empty run_century(from: 1600).buckets
      assert_equal ["4th c. CE"], run_century(from: 300, to: 400).buckets.map(&:label)
      assert_equal ["15th c. CE"], run_century(from: 1400, to: 1600).buckets.map(&:label)
    end

    def test_passage_grain_annal_rows_do_not_multiply_the_document
      # A chronicle (P16-3) carries one document-grain envelope row plus one
      # passage-grain row per annal; the histogram counts the DOCUMENT once,
      # via the envelope, or it would tally a 163-annal chronicle 163 times.
      seed("urn:chronicle", "лѣто", 851, 1110)
      doc_id = @catalog[:documents].where(urn: "urn:chronicle").get(:id)
      [[851, 852], [1109, 1110]].each_with_index do |(nb, na), i|
        @catalog[:document_axes].insert(
          document_id: doc_id, not_before: nb, not_after: na, precision: "am",
          axis_source: "torot", passage_seq_from: i, passage_seq_to: i
        )
      end
      result = run_century
      assert_equal 1, result.total_documents
      # The envelope covers three centuries (851–1110): counted once, in
      # no century (Store::CenturyPlacement), never in the 9th.
      assert_empty result.buckets
      assert_equal 1, result.unplaced.documents
    end

    # A document is counted, not its date rows: two rows in one century
    # count it once there; rows in two centuries count it in each, and
    # once in the total.
    def test_a_document_with_several_date_rows_counts_once_per_century
      seed("urn:a", "x", 210, 220)
      doc = @catalog[:documents].where(urn: "urn:a").get(:id)
      @catalog[:document_axes].insert(document_id: doc, not_before: 230, not_after: 240, axis_source: "hgv")
      @catalog[:document_axes].insert(document_id: doc, not_before: 310, not_after: 320, axis_source: "hgv")
      result = run_century
      assert_equal([["3rd c. CE", 1], ["4th c. CE", 1]], result.buckets.map { |b| [b.label, b.documents] })
      assert_equal 1, result.total_documents
    end

    def test_undated_documents_are_absent
      Nabu::Store::Document.create(
        source_id: @source.id, urn: "urn:undated", title: "u", language: "grc",
        content_sha256: "u", revision: 1, withdrawn: false
      )
      seed("urn:a", "x", -113, -113)
      result = run_century
      assert_equal 1, result.total_documents # only the dated one
      assert_nil result.unplaced
    end

    # -- the documents counted in no century (Store::CenturyPlacement) -----

    # SB XXX 17451's HGV dating "I - VI" (1–600) no longer puts the papyrus
    # among the first-century documents: it is counted, in a row of its
    # own, and in the total.
    def test_a_range_over_two_centuries_is_counted_in_no_century
      seed("urn:a", "ἰνδικτίωνος", 350, 360)
      seed("urn:wide", "ἰνδικτίωνος", 1, 600)
      seed("urn:two", "ἰνδικτίωνος", 301, 500) # two centuries: its earliest
      result = run_century(query: "ἰνδικτίωνος")
      assert_equal([["4th c. CE", 2]], result.buckets.map { |b| [b.label, b.documents] })
      assert_equal ["not placed in a century", 1], [result.unplaced.label, result.unplaced.documents]
      assert_equal 3, result.total_documents
      assert_equal 1, result.multi_century # 301–500; the unplaced range is not a span of a placed row
    end

    # A narrow row places the document; its wide row adds nothing.
    def test_a_document_with_a_narrow_row_is_placed_by_it
      seed("urn:a", "x", 1, 600)
      doc = @catalog[:documents].where(urn: "urn:a").get(:id)
      @catalog[:document_axes].insert(document_id: doc, not_before: 350, not_after: 360, axis_source: "hgv")
      result = run_century
      assert_equal(["4th c. CE"], result.buckets.map(&:label))
      assert_nil result.unplaced
    end

    # A fragment collection the TLG canon titles "Fragmenta" carries only
    # its author's era; neither it nor another edition of the same work is
    # counted in that era.
    def test_a_fragment_collection_counts_in_no_century
      canon = Nabu::Store::Source.create(slug: "cllg-freed", name: "C", adapter_class: "T", license_class: "open")
      seed("urn:cts:greekLit:tlg1337.tlg001.cllg-grc1", "ἰνδικτίωνος", -100, 100)
      fragments = @catalog[:documents].where(urn: "urn:cts:greekLit:tlg1337.tlg001.cllg-grc1")
      fragments.update(source_id: canon.id,
                       metadata_json: JSON.generate("tlg" => "tlg1337.tlg001", "work_title" => "Fragmenta Graeca"))
      seed("urn:nabu:glaux:1337-001", "ἰνδικτίωνος", -100, 100)
      seed("urn:a", "ἰνδικτίωνος", 350, 360)
      result = run_century(query: "ἰνδικτίωνος")
      assert_equal ["4th c. CE"], result.buckets.map(&:label)
      assert_equal 2, result.unplaced.documents
    end

    # A document the table names (config/century_placement.yml): the
    # Corinth stone whose dating is that of the erased Latin dedication.
    def test_a_document_the_table_names_counts_in_no_century
      seed("urn:nabu:edcs:31900114", "ἰνδικτιῶνος", 101, 200)
      result = run_century
      assert_empty result.buckets
      assert_equal 1, result.unplaced.documents
    end
  end
end
