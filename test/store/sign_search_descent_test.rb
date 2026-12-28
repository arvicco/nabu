# frozen_string_literal: true

require "test_helper"
require "json"
require "support/letter_descent_shelf"

# Store::SignSearchDescent: the letter-descent part of the sign search
# index — every edge a Translingual character entry states, filed under
# the child (descent-up) and under the parent (descent-down), each citing
# the shelf entry it was read from. Built from real records of the held
# extraction loaded as the shelf.
class SignSearchDescentStoreTest < Minitest::Test
  include StoreTestDB
  include LetterDescentShelf

  def setup
    @catalog = store_test_db
    @summary = with_letter_descent_library(@catalog)
  end

  def rows(kind, key)
    @catalog[:sign_search].where(script: "letter", kind: kind, key: key)
  end

  def test_an_edge_is_filed_under_its_child_and_under_its_parent
    assert_nil @summary.problem
    assert_includes rows("descent-up", "Α").select_map(:sign), "𐤀"
    assert_includes rows("descent-down", "𐤀").select_map(:sign), "Α"
    assert_operator @summary.parts.fetch("letter descent-up"), :positive?
    assert_equal @summary.parts.fetch("letter descent-up"), @summary.parts.fetch("letter descent-down")
  end

  def test_each_edge_cites_the_entry_it_was_read_from_and_how
    row = rows("descent-up", "Α").where(sign: "𐤀").first
    edge = JSON.parse(row[:text])
    assert_equal "prose", row[:field]
    assert_equal "A", edge.fetch("entry"), "the chain is read from the entry of A"
    urn = @catalog[:dictionary_entries].where(headword: "A").get(:urn)
    assert_equal urn, edge.fetch("urn")
    assert_equal "derived from", edge.fetch("relation")
    assert_equal "Phoenician letter", edge.fetch("parent_label")
    assert_equal "aleph", edge.fetch("parent_name")
    assert_match(/\Aderived from the Phoenician letter 𐤀/, edge.fetch("said"))
  end

  def test_the_descendants_list_is_filed_with_its_grouping_nodes
    assert_equal %w[descendants prose], rows("descent-down", "𑀅").where(sign: "अ").select_map(:field).sort,
                 "𑀅's Descendants list and अ's own etymology both state the step: filed once from each"
    edge = JSON.parse(rows("descent-down", "𑀅").where(sign: "अ", field: "descendants").get(:text))
    assert_equal %w[Gupta Nagari], edge.fetch("through")
    assert_equal "Devanagari script", edge.fetch("child_label")
    assert_includes rows("descent-down", "अ").select_map(:sign), "𑘁"
  end

  def test_without_the_shelf_nothing_is_filed
    db = store_test_db
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "wiktionary-mul"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("wiktionary-mul"), "descent-lines.jsonl"),
                   File.join(dir, "wiktionary-mul", Nabu::Adapters::WiktionaryMul::FILENAME))
      rows = []
      Nabu::Store::SignSearchDescent.each_row(db, dir) { |row| rows << row }
      assert_empty rows, "an edge cites an entry the library holds, or it is not filed"
    end
  end
end
