# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Show#window — the lines around one passage, in document
  # order, with the asked passage among them and the count of lines left
  # before and after; and the document's own upstream address
  # (Nabu::DocumentAddresses) on the passage, document and range results.
  class ShowWindowTest < Minitest::Test
    include StoreTestDB

    DOC = "urn:d:poem"

    def setup
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "cantus", name: "Cantus", adapter_class: "TestAdapter",
                                           license_class: "open")
      @document = Nabu::Store::Document.create(
        source_id: @source.id, urn: DOC, title: "Poem", language: "lat", content_sha256: "x", revision: 1,
        metadata_json: JSON.generate("url" => "https://cantusdatabase.org/chant/7/")
      )
      (1..10).each do |line|
        Nabu::Store::Passage.create(document_id: @document.id, urn: "#{DOC}:#{line}", sequence: line * 10,
                                    language: "lat", text: "line #{line}", text_normalized: "line #{line}",
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1)
      end
    end

    def query = Nabu::Query::Show.new(catalog: @catalog)

    def window(urn, before:, after:)
      shown = query
      shown.window(shown.run(urn), before: before, after: after)
    end

    def test_the_window_centres_on_the_passage
      win = window("#{DOC}:5", before: 2, after: 3)

      assert_equal %W[#{DOC}:3 #{DOC}:4 #{DOC}:5 #{DOC}:6 #{DOC}:7 #{DOC}:8], win.passages.map(&:urn)
      assert_equal "#{DOC}:5", win.anchor_urn
      assert_equal 2, win.more_before
      assert_equal 2, win.more_after
    end

    def test_the_window_stops_at_the_documents_ends
      first = window("#{DOC}:1", before: 4, after: 1)
      assert_equal %W[#{DOC}:1 #{DOC}:2], first.passages.map(&:urn)
      assert_equal [0, 8], [first.more_before, first.more_after]

      last = window("#{DOC}:10", before: 1, after: 4)
      assert_equal %W[#{DOC}:9 #{DOC}:10], last.passages.map(&:urn)
      assert_equal [8, 0], [last.more_before, last.more_after]
    end

    def test_the_document_address_is_held_where_the_registry_names_its_field
      urls = [query.run("#{DOC}:5"), query.run(DOC), query.run("#{DOC}:2-4")].map(&:document_url)
      assert_equal ["https://cantusdatabase.org/chant/7/"] * 3, urls
    end

    def test_a_source_without_a_registry_line_holds_no_address
      @catalog[:sources].where(id: @source.id).update(slug: "unlisted")
      assert_nil query.run("#{DOC}:5").document_url
      assert_nil query.run(DOC).document_url
    end
  end
end
