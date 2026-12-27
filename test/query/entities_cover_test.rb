# frozen_string_literal: true

require "test_helper"

module Query
  # The marked lane's substring tests (Query::Entities#passage_ids): a
  # term that holds another term is dropped — every key it finds the
  # shorter term finds too — so the same names are found with fewer passes.
  class EntitiesCoverTest < Minitest::Test
    include StoreTestDB

    def cover(terms) = Nabu::Query::Entities.new(catalog: nil).send(:substring_cover, terms)

    def test_a_term_holding_another_term_is_dropped
      assert_equal %w[κροισο κροισω croesus croeso],
                   cover(%w[κροισος κροισο κροισου κροισω κροισων croesus croeso croesos])
    end

    def test_unrelated_terms_all_stay
      assert_equal %w[athens attica], cover(%w[athens attica])
    end

    def test_one_term_stays
      assert_equal %w[κροισοσ], cover(%w[κροισοσ])
    end

    KEYS = ["κροισοσ", "κροισου\u001Fpers:1", "ὁ κροισων", "croesus rex", "cresus", "kresus", "croesi",
            "croeso_x", "athens", "κυροσ", "xcroesumx", "cr", "κροι"].freeze

    # The grouped tests find exactly the names a plain OR of every term
    # finds (a key holds any term as a substring).
    def test_the_marked_lane_finds_every_key_holding_any_term
      catalog = store_test_db
      source = Nabu::Store::Source.create(slug: "m", name: "m", adapter_class: "T", license_class: "open")
      KEYS.each_with_index do |key, i|
        id = catalog[:passage_entity_names].insert(source_id: source.id, type: "person", text: key, search_key: key)
        catalog[:passage_entities].insert(name_id: id, passage_id: 100 + i)
      end
      query = Nabu::Query::Entities.new(catalog: catalog)
      [%w[κροισοσ κροισου κροισων croesus croesi croesum croeso cresus kresus],
       %w[Κροῖσος croeso_], %w[cr], %w[athens κυρος], %w[κροι κροισου]].each do |terms|
        folded = terms.map { |term| Nabu::Store::EntityIndex.fold(term) }
        expected = KEYS.each_index.select { |i| folded.any? { |term| KEYS[i].include?(term) } }.map { |i| 100 + i }
        assert_equal expected, query.passage_ids(terms).sort, terms.inspect
      end
    end
  end
end
