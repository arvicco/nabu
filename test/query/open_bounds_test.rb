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

    def doc(urn, rows, source: @grc, language: "grc")
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                              content_sha256: urn, revision: 1, withdrawn: false)
      rows.each do |not_before, not_after|
        @catalog[:document_axes].insert(document_id: document.id, not_before: not_before, not_after: not_after,
                                        precision: "x", axis_source: "t")
      end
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
  end
end
