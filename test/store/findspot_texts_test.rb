# frozen_string_literal: true

require "test_helper"
require "json"

# Store::FindspotTexts: the distinct findspot texts of the id-less
# documents, what the place card's unlinked tail reads. The card answers
# the same from the table as from the walk of the index, for every term;
# a source changed since the build is walked live; a table not built or
# built by other code leaves the walk to answer.
class FindspotTextsTest < Minitest::Test
  include StoreTestDB
  include BuilderWriteLaw

  Texts = Nabu::Store::FindspotTexts

  def setup
    @catalog = store_test_db
  end

  def source(slug)
    @catalog[:sources].where(slug: slug).get(:id) ||
      @catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
  end

  def document(slug, name, metadata, withdrawn: false)
    @catalog[:documents].insert(source_id: source(slug), urn: "urn:t:#{slug}:#{name}", title: name, language: "grc",
                                content_sha256: name, revision: 1, withdrawn: withdrawn,
                                metadata_json: JSON.generate(metadata))
  end

  def seed
    document("edh", "a", { "place" => { "ancient" => "Sparta", "modern" => "Sparti" } })
    document("edh", "b", { "place" => { "ancient" => "SPARTA" } })
    document("edh", "c", { "place" => { "ancient" => "Sparta" } })
    document("edh", "d", { "place" => { "ancient" => "Corduba" } })
    document("iip", "e", { "place" => { "settlement" => "sparta region" }, "findspot" => "near Sparta" })
    document("iip", "f", { "findspot" => "100% Sparta_ town" })
    document("iip", "g", { "place" => { "ancient" => "Sparta", "pleiades" => "570685" } })
    document("iip", "h", { "place" => { "ancient" => "Sparta" } }, withdrawn: true)
    document("iip", "i", { "title" => "no place" })
    document("ogham", "j", { "findspot" => { "townland" => "Spartagh" } })
  end

  def place = Nabu::Query::Place.new(catalog: @catalog)

  def walked(term) = place.send(:counts_by_slug, place.send(:unlinked_rows, term).select_map(:source_id))

  TERMS = ["Sparta", "sparta", "SPARTA", "spart", "Corduba", "sparti", "a", "100%", "_ town", "%", "_",
           "sparta region", "near sparta", "Spartagh", "nowhere", "townland", "a\u001fs"].freeze

  def test_the_table_answers_every_term_as_the_walk_does
    seed
    before = TERMS.to_h { |term| [term, place.send(:unlinked, term)] }
    assert_equal TERMS.to_h { |term| [term, walked(term)] }, before, "without a build the walk answers"

    summary = Texts.rebuild!(catalog: @catalog)
    refute_nil Texts.stamped(@catalog)
    after = TERMS.to_h { |term| [term, place.send(:unlinked, term)] }
    assert_equal TERMS.to_h { |term| [term, walked(term)] }, after, "the table answers as the walk does"
    assert_equal [["edh", 3], ["iip", 2], ["ogham", 1]], place.send(:unlinked, "Sparta")
    assert_equal 7, summary.documents, "the live id-less documents carrying a findspot text"
    assert_equal 6, summary.rows, "two edh documents share one folded text (case folds)"
  end

  def test_the_table_reads_the_distinct_texts_alone
    seed
    Texts.rebuild!(catalog: @catalog)
    rows = @catalog[:findspot_texts].select_map(%i[folded documents])
    assert_includes rows, ["sparta\u001f\u001f\u001f", 2], "lower()ed, joined by the unit separator, counted"
    refute(rows.any? { |folded, _| folded.include?("570685") || folded.empty? })
  end

  def test_a_source_changed_since_the_build_is_walked_live
    seed
    Texts.rebuild!(catalog: @catalog)
    document("edh", "k", { "place" => { "ancient" => "Sparta" } })
    assert_equal [["edh", 3], ["iip", 2], ["ogham", 1]], place.send(:unlinked, "Sparta"),
                 "the stamp still holds: the table answers"

    Texts.source_changed!(@catalog, source("edh"))
    assert_equal [["edh", 4], ["iip", 2], ["ogham", 1]], place.send(:unlinked, "Sparta"), "edh alone is walked"
    assert_equal [["iip", 1]], place.send(:unlinked, "100%")
  end

  def test_a_moved_document_count_stales_the_source
    seed
    @catalog[:source_aggregates].insert(source_id: source("edh"), documents_count: 4, passages_count: 0,
                                        updated_at: Time.now)
    Texts.rebuild!(catalog: @catalog)
    assert_includes Texts.stamped(@catalog), source("edh")
    @catalog[:source_aggregates].where(source_id: source("edh")).update(documents_count: 5)
    refute_includes Texts.stamped(@catalog), source("edh")
  end

  def test_a_source_registered_after_the_build_is_walked_live
    seed
    Texts.rebuild!(catalog: @catalog)
    document("new", "l", { "findspot" => "Sparta" })
    assert_equal [["edh", 3], ["iip", 2], ["new", 1], ["ogham", 1]], place.send(:unlinked, "Sparta")
  end

  def test_a_table_built_by_other_code_is_not_read
    seed
    Texts.rebuild!(catalog: @catalog)
    @catalog[:findspot_texts_stamps].where(key: "code").update(value: "other")
    assert_nil Texts.stamped(@catalog)
    @catalog[:findspot_texts].update(documents: 99)
    assert_equal [["edh", 3], ["iip", 2], ["ogham", 1]], place.send(:unlinked, "Sparta"), "the walk answers"
  end

  def test_the_build_is_idempotent
    seed
    Texts.rebuild!(catalog: @catalog)
    first = @catalog[:findspot_texts].order(:source_id, :folded).all
    Texts.refresh!(catalog: @catalog)
    assert_equal first, @catalog[:findspot_texts].order(:source_id, :folded).all
  end

  def test_a_catalogue_without_the_tables_builds_nothing
    @catalog.drop_table(:findspot_texts_stamps)
    assert_nil Texts.rebuild!(catalog: @catalog)
    assert_nil Texts.stamped(@catalog)
    assert_match(/NOT BUILT/, Texts.report_line(nil))
  end

  # -- the builder write law -------------------------------------------------

  def builder_law_catalog
    seed if @catalog[:documents].empty?
    @catalog
  end

  def builder_law_build!(db) = Texts.rebuild!(catalog: db)

  def builder_law_starve!(db)
    db[:documents].update(metadata_json: "{}")
  end

  def builder_law_rows(db) = db[:findspot_texts]
end
