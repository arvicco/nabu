# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::OpenBounds: the footer count of documents a date window
  # left out because their one known bound lies outside it.
  class OpenBoundsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @grc = Nabu::Store::Source.create(slug: "pg", name: "PG", adapter_class: "T", license_class: "open")
      @lat = Nabu::Store::Source.create(slug: "pl", name: "PL", adapter_class: "T", license_class: "open")
    end

    # +rows+: [not_before, not_after] or [not_before, not_after, date_class]
    # (a "silver" class rides the silver-dates lane).
    def doc(urn, rows, source: @grc, language: "grc", license: nil)
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                              content_sha256: urn, revision: 1, withdrawn: false,
                                              license_override: license)
      rows.each do |not_before, not_after, klass|
        lane = klass == "silver" ? Nabu::Store::SilverDates::AXIS_SOURCE : "t"
        @catalog[:document_axes].insert(document_id: document.id, not_before: not_before, not_after: not_after,
                                        precision: "x", axis_source: lane, date_class: klass)
      end
      document
    end

    def passage(document, language)
      @catalog[:passages].insert(document_id: document.id, urn: "#{document.urn}:1", sequence: 0, text: "x",
                                 text_normalized: "x", language: language, withdrawn: false,
                                 content_sha_raw: "#{document.urn}p", revision: 1)
    end

    def left_out(**) = Nabu::Query::OpenBounds.new(catalog: @catalog).left_out(**)

    def test_counts_the_documents_each_open_end_turned_away
      doc("urn:pg1", [[nil, 325]])
      doc("urn:pg2", [[nil, 200]])
      doc("urn:hum", [[1500, nil]])
      doc("urn:classic", [[-350, -300]])
      doc("urn:undated", [])
      assert_equal 2, left_out(from: -500, to: -300), "both lower-open documents, nothing else"
      assert_equal 1, left_out(from: 1600, to: nil), "the upper-open document starts before 1600"
      assert_equal 0, left_out(from: 100, to: 400), "the window reaches both known bounds"
      assert_equal 0, left_out(from: nil, to: nil), "no window, nothing left out"
    end

    def test_a_document_another_row_keeps_is_not_counted
      doc("urn:both", [[nil, 325], [-400, -350]])
      assert_equal 0, left_out(from: -500, to: -300)
    end

    def test_the_document_filters_scope_the_count
      doc("urn:pg", [[nil, 325]])
      doc("urn:pl", [[nil, 325]], source: @lat, language: "lat")
      assert_equal 2, left_out(from: -500, to: -300)
      assert_equal 1, left_out(from: -500, to: -300, lang: "lat")
      assert_equal 1, left_out(from: -500, to: -300, source: "pg")
      assert_equal 0, left_out(from: -500, to: -300, sources: %w[none])
    end

    # --place resolves as the page resolves it: an identity reaches the
    # documents carrying its reference whatever their place is called.
    def test_a_place_is_read_through_its_identities_as_the_page_reads_it
      tello = doc("urn:tello", [[nil, 325]])
      @catalog[:document_axes].insert(document_id: tello.id, place_name: "Tello", place_ref: "tm:2810",
                                      precision: "x", axis_source: "t")
      doc("urn:elsewhere", [[nil, 325]])
      assert_equal 1, left_out(from: -500, to: -300, place: "tm:2810")
      assert_equal 1, left_out(from: -500, to: -300, place: "Tello"), "the name lane still answers"
    end

    def test_under_date_basis_the_primary_row_is_read_silver_included
      doc("urn:est", [[nil, 325, "silver"]])
      doc("urn:upstream", [[nil, 325, "composition"]])
      assert_equal 1, left_out(from: -500, to: -300), "the any-row window never reads a silver estimate"
      assert_equal 1, left_out(from: -500, to: -300, date_basis: %w[silver]),
                   "a window over silver estimates leaves out the one-bound estimate"
      assert_equal 1, left_out(from: -500, to: -300, date_basis: %w[composition])
      assert_equal 2, left_out(from: -500, to: -300, date_basis: %w[composition silver])
    end

    def test_under_date_basis_only_the_primary_row_counts
      # The upstream row outranks the silver estimate, so the estimate is no
      # primary row and --date-basis silver never reads it.
      doc("urn:both", [[nil, 325, "silver"], [-400, -350, "composition"]])
      assert_equal 0, left_out(from: -500, to: -300, date_basis: %w[silver])
    end

    def test_the_held_out_license_classes_are_not_counted
      doc("urn:open", [[nil, 325]])
      doc("urn:held", [[nil, 325]], license: "restricted")
      assert_equal 2, left_out(from: -500, to: -300)
      assert_equal 1, left_out(from: -500, to: -300, hold_out: %w[restricted research_private])
      assert_equal 1, left_out(from: -500, to: -300, license: %w[restricted])
    end

    def test_a_language_list_reads_every_code
      doc("urn:pg", [[nil, 325]])
      doc("urn:pl", [[nil, 325]], source: @lat, language: "lat")
      assert_equal 2, left_out(from: -500, to: -300, lang: %w[grc lat])
    end

    def test_lect_on_the_pair_path_reads_the_passages_of_the_pairs
      registry = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      refute Nabu::Store::LectFacets.materialized?(@catalog), "no lect facet rows: the pair path"
      passage(doc("urn:pl", [[nil, 325]], source: @lat, language: "lat"), "lat")
      passage(doc("urn:pg", [[nil, 325]]), "grc")
      bounds = Nabu::Query::OpenBounds.new(catalog: @catalog, lects: registry)
      assert_equal 1, bounds.left_out(from: -500, to: -300, lect: "lat")
      assert_equal 1, bounds.left_out(from: -500, to: -300, lect: "grc")
      assert_equal 0, bounds.left_out(from: -500, to: -300, lect: "san")
    end

    def test_lect_on_the_facet_path_reads_the_facet
      registry = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      passage(doc("urn:pl", [[nil, 325]], source: @lat, language: "lat"), "lat")
      passage(doc("urn:pg", [[nil, 325]]), "grc")
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      bounds = Nabu::Query::OpenBounds.new(catalog: @catalog, lects: registry)
      assert_equal 1, bounds.left_out(from: -500, to: -300, lect: "lat")
    end

    def test_the_sentence
      assert_match(/\A1 document left out: dated only "not after"/, Nabu::Query::OpenBounds.sentence(1))
      assert_match(/\A1,234 documents left out/, Nabu::Query::OpenBounds.sentence(1234))
    end
  end
end
