# frozen_string_literal: true

require "test_helper"

# The language curve of a registry node: beside the precompiled rows of
# its stored code, the documents a rule or a date band placed on the node
# under ANOTHER code, each at its own envelope-midpoint century (the
# rollup's own date bucket). The node's own spellings are never drawn
# twice.
class LanguageCensusTest < Minitest::Test
  include StoreTestDB

  def setup
    @catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "calfa-inscriptions", name: "calfa", adapter_class: "TestAdapter",
                                        license_class: "open")
    @source_id = source.id
    @catalog[:language_curve].insert(language: "axm", century: 13, basis: nil, source_id: @source_id,
                                     documents: 1, passages: 2)
    @catalog[:source_stats_languages].insert(source_id: @source_id, language: "axm", documents: 1, passages: 2)
    @catalog[:source_stats_languages].insert(source_id: @source_id, language: "xcl", documents: 4, passages: 9)
    notice("1271", "xcl", "axm", [1271, 1271], 3)
    notice("1215", "xcl", "axm", [1210, 1220], 2)
    notice("1650", "xcl", "axm", [1650, 1650], 1)
    notice("undated", "xcl", "axm", nil, 1)
    notice("own", "axm", "axm", [1300, 1300], 5)
    notice("bare", "xcl", nil, [1250, 1250], 4)
    @lects = Nabu::Lects.new(anchors: { "xcl" => { "name" => "Classical Armenian" },
                                        "axm" => { "name" => "Middle Armenian", "parent" => "xcl" } },
                             codemap: {})
  end

  def teardown
    @catalog.disconnect
  end

  def notice(stem, language, lect, dates, passages)
    id = @catalog[:documents].insert(source_id: @source_id, urn: "urn:t:#{stem}", language: language,
                                     content_sha256: "x")
    @catalog[:document_facets].insert(document_id: id, facet: "lect", value: lect) if lect
    if dates
      @catalog[:document_axes].insert(document_id: id, not_before: dates[0], not_after: dates[1],
                                      axis_source: "test")
    end
    passages.times do |index|
      @catalog[:passages].insert(document_id: id, urn: "urn:t:#{stem}:#{index}", sequence: index,
                                 language: language, text: "t", text_normalized: "t", content_sha_raw: "x")
    end
  end

  def test_the_curve_of_a_node_draws_the_documents_placed_on_it
    result = Nabu::Query::LanguageCensus.new(catalog: @catalog).curve("axm", lects: @lects)
    by_century = result.points.to_h { |point| [point.century, [point.documents, point.passages]] }
    assert_equal({ 13 => [3, 7], 17 => [1, 1], nil => [1, 1] }, by_century,
                 "the stored axm row (13th c.) plus the 1271 and 1210–1220 notices; the own-code " \
                 "axm document is the stored row's, never drawn again; the bare xcl notice never")
    assert_equal [5, 9], [result.documents, result.passages]
  end

  def test_without_the_registry_the_curve_is_the_stored_code_alone
    result = Nabu::Query::LanguageCensus.new(catalog: @catalog).curve("axm")
    assert_equal([[13, 1, 2]], result.points.map { |point| [point.century, point.documents, point.passages] })
  end
end
