# frozen_string_literal: true

require "test_helper"

# What a registry node holds: the documents whose materialized lect
# resolution (the lect facet — the one resolution the library keeps for a
# document's stage, whether a date band, a rule, an override or a hand
# ruling reached it) is the node or lies under it, and their passages in
# the document's own language.
class LectHoldingsTest < Minitest::Test
  include StoreTestDB

  def setup
    @catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "hgds", name: "hgds", adapter_class: "TestAdapter",
                                        license_class: "open")
    @source_id = source.id
    document("hgds:a", "hu", "hu:old", { "hu" => 3, "lat" => 2 })
    document("hgds:b", "hu", "hu:old~latn", { "hu" => 4 })
    document("hgds:c", "hu", "hu:mid", { "hu" => 5 })
    document("hgds:d", "hu", nil, { "hu" => 6 })
    document("hgds:e", "ohu", "hu:old", { "ohu" => 7 })
    document("hgds:gone", "hu", "hu:old", { "hu" => 8 }, withdrawn: true)
    document("hgds:f", "hu", "hu:older", { "hu" => 9 })
  end

  def teardown
    @catalog.disconnect
  end

  def document(stem, language, lect, passages, withdrawn: false)
    id = @catalog[:documents].insert(source_id: @source_id, urn: "urn:t:#{stem}", language: language,
                                     content_sha256: "x", withdrawn: withdrawn)
    @catalog[:document_facets].insert(document_id: id, facet: "lect", value: lect) if lect
    sequence = 0
    passages.each do |code, count|
      count.times do
        sequence += 1
        @catalog[:passages].insert(document_id: id, urn: "urn:t:#{stem}:#{sequence}", sequence: sequence,
                                   language: code, text: "t", text_normalized: "t", content_sha_raw: "x")
      end
    end
  end

  def test_a_node_holds_the_documents_resolved_onto_it_or_under_it
    holding = Nabu::Query::LectHoldings.count(@catalog, "hu:old")
    assert_equal "hu:old", holding.lect
    assert_equal 3, holding.documents, "hu:old and hu:old~latn and the ohu-stored one; never hu:older"
    assert_equal 3 + 4 + 7, holding.passages, "passages in the document's own language only"
  end

  def test_documents_stored_under_excluded_codes_are_left_to_their_code
    holding = Nabu::Query::LectHoldings.count(@catalog, "hu:old", exclude_codes: ["ohu"])
    assert_equal [2, 7], [holding.documents, holding.passages]
  end

  def test_a_node_nothing_resolves_to_holds_nothing
    holding = Nabu::Query::LectHoldings.count(@catalog, "hu:new")
    assert_equal [0, 0], [holding.documents, holding.passages]
  end
end
