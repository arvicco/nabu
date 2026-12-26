# frozen_string_literal: true

require "test_helper"

# Nabu::Query::DateBasis (P122-1): the closed date-class vocabulary behind
# `search --date-basis` — parse, normalize, refuse unknowns naming the set.
class QueryDateBasisTest < Minitest::Test
  def test_known_set_is_the_stored_vocabulary
    assert_equal %w[artifact attributed composition edition silver], Nabu::Query::DateBasis::KNOWN
    assert_equal Nabu::Store::SilverDates::DATE_CLASS, Nabu::Query::DateBasis::SILVER,
                 "the projection mints exactly the class the filter names"
  end

  def test_the_attributed_class_is_the_reference_table_lanes
    assert_equal Nabu::Store::TimelineBuilder::MetadataDates::ATTRIBUTED_CLASS, Nabu::Query::DateBasis::ATTRIBUTED
  end

  def test_the_silver_lane_name_is_the_projections
    assert_equal Nabu::Store::SilverDates::AXIS_SOURCE, Nabu::Query::DateBasis::SILVER_AXIS_SOURCE
  end

  # The primary-row rank: composition, artifact, attributed (a reference
  # work's date of the object), edition, then the silver lane whatever
  # class it carries; a NULL class (pre-058) is artifact.
  def test_rank_orders_the_classes_and_puts_the_silver_lane_last
    basis = Nabu::Query::DateBasis
    ranks = [{ date_class: "composition" }, { date_class: "artifact" }, { date_class: nil },
             { date_class: "attributed" }, { date_class: "edition" },
             { date_class: "composition", axis_source: "silver-dates" }]
            .map { |row| basis.rank(row) }
    assert_equal [0, 1, 1, 2, 3, 4], ranks
  end

  def test_rank_expr_agrees_with_rank
    db = Sequel.sqlite
    db.create_table(:document_axes) do
      String :axis_source
      String :date_class
    end
    rows = [%w[a composition], %w[a artifact], ["a", nil], %w[a attributed], %w[a edition],
            %w[silver-dates composition]]
    rows.each { |source, klass| db[:document_axes].insert(axis_source: source, date_class: klass) }
    assert_equal [0, 1, 1, 2, 3, 4], db[:document_axes].select_map(Nabu::Query::DateBasis.rank_expr)
  end

  def test_absent_value_is_no_filter
    assert_nil Nabu::Query::DateBasis.parse(nil)
  end

  def test_comma_list_parses_sorted_and_deduplicated
    assert_equal %w[artifact composition], Nabu::Query::DateBasis.parse(" Composition, artifact,composition ")
    assert_equal %w[edition], Nabu::Query::DateBasis.parse(%w[edition])
  end

  def test_unknown_class_is_refused_naming_the_known_set
    error = assert_raises(Nabu::Error) { Nabu::Query::DateBasis.parse("artifact,model") }
    assert_match(/unknown date basis "model"/, error.message)
    assert_match(/choose from artifact, attributed, composition, edition, silver/, error.message)
  end

  def test_empty_list_is_refused
    assert_raises(Nabu::Error) { Nabu::Query::DateBasis.parse(" , ") }
  end

  # The century of a row's midpoint, on the astronomical line (no year 0).
  def test_century_of_a_rows_midpoint
    century = ->(from, to) { Nabu::Query::DateBasis.century(from, to) }
    assert_equal(-8, century.call(-800, -701))
    assert_equal(-1, century.call(-29, -19))
    assert_equal(1, century.call(1, 200))
    assert_equal(-1, century.call(-30, 14), "a range across the era falls by its midpoint (9 BCE)")
    assert_equal(1, century.call(-10, 30), "midpoint 10 CE")
    assert_equal(9, century.call(801, 900))
    assert_equal(19, century.call(1873, nil), "one bound alone")
    assert_equal(-2, century.call(nil, -101))
    assert_nil century.call(nil, nil)
  end
end
