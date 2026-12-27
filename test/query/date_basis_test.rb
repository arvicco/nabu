# frozen_string_literal: true

require "test_helper"

# Nabu::Query::DateBasis (P122-1): the closed date-class vocabulary behind
# `search --date-basis` — parse, normalize, refuse unknowns naming the set.
class QueryDateBasisTest < Minitest::Test
  def test_known_set_is_the_stored_vocabulary
    assert_equal %w[artifact attributed composition edition lifetime silver], Nabu::Query::DateBasis::KNOWN
    assert_equal Nabu::Store::SilverDates::DATE_CLASS, Nabu::Query::DateBasis::SILVER,
                 "the projection mints exactly the class the filter names"
  end

  def test_the_attributed_class_is_the_reference_table_lanes
    assert_equal Nabu::Store::TimelineBuilder::MetadataDates::ATTRIBUTED_CLASS, Nabu::Query::DateBasis::ATTRIBUTED
  end

  # The lanes that date by an author's life mint exactly the class the
  # filter names.
  def test_the_lifetime_lanes_mint_the_lifetime_class
    lifetime = Nabu::Query::DateBasis::LIFETIME
    builder = Nabu::Store::TimelineBuilder
    assert_equal lifetime, builder::PhiConcordanceDates::LIFETIME_CLASS
    assert_equal Nabu::Query::DateBasis::COMPOSITION, builder::PhiConcordanceDates::ERA_CLASS
    assert_equal lifetime, builder::ItkcAuthorDates::DATE_CLASS
    assert_equal lifetime, builder::UdSentenceDates::LIFETIME
    assert_includes builder::MetadataDates::STRUCTURED_CLASSES, lifetime
  end

  def test_the_silver_lane_name_is_the_projections
    assert_equal Nabu::Store::SilverDates::AXIS_SOURCE, Nabu::Query::DateBasis::SILVER_AXIS_SOURCE
  end

  # The primary-row rank: composition, the author's lifetime, artifact,
  # attributed (a reference work's date of the object), edition, then the
  # silver lane whatever class it carries; a NULL class (pre-058) is
  # artifact.
  def test_rank_orders_the_classes_and_puts_the_silver_lane_last
    basis = Nabu::Query::DateBasis
    ranks = [{ date_class: "composition" }, { date_class: "lifetime" }, { date_class: "artifact" },
             { date_class: nil }, { date_class: "attributed" }, { date_class: "edition" },
             { date_class: "composition", axis_source: "silver-dates" }]
            .map { |row| basis.rank(row) }
    assert_equal [0, 1, 2, 2, 3, 4, 5], ranks
  end

  # A work's own composition date outranks its author's lifetime, and the
  # lifetime outranks a manuscript's or a print's date: the life bounds the
  # work, the copy does not.
  def test_a_lifetime_ranks_after_composition_and_before_artifact
    basis = Nabu::Query::DateBasis
    assert_operator basis.rank(date_class: "composition"), :<, basis.rank(date_class: "lifetime")
    assert_operator basis.rank(date_class: "lifetime"), :<, basis.rank(date_class: "artifact")
  end

  # What a reader is shown for a class: the lifetime names whose life it
  # is, an edition's year says it is the print's; the rest read as stored.
  def test_labels_name_the_lifetime_and_the_print
    basis = Nabu::Query::DateBasis
    assert_equal "author's lifetime", basis.label("lifetime")
    assert_equal "edition's print year", basis.label("edition")
    assert_equal "composition", basis.label("composition")
    assert_equal "artifact", basis.label(nil)
  end

  def test_rank_expr_agrees_with_rank
    db = Sequel.sqlite
    db.create_table(:document_axes) do
      String :axis_source
      String :date_class
    end
    rows = [%w[a composition], %w[a lifetime], %w[a artifact], ["a", nil], %w[a attributed], %w[a edition],
            %w[silver-dates composition]]
    rows.each { |source, klass| db[:document_axes].insert(axis_source: source, date_class: klass) }
    assert_equal [0, 1, 2, 2, 3, 4, 5], db[:document_axes].select_map(Nabu::Query::DateBasis.rank_expr)
  end

  def test_absent_value_is_no_filter
    assert_nil Nabu::Query::DateBasis.parse(nil)
  end

  def test_comma_list_parses_sorted_and_deduplicated
    assert_equal %w[artifact composition], Nabu::Query::DateBasis.parse(" Composition, artifact,composition ")
    assert_equal %w[edition], Nabu::Query::DateBasis.parse(%w[edition])
    assert_equal %w[lifetime], Nabu::Query::DateBasis.parse("lifetime")
  end

  def test_unknown_class_is_refused_naming_the_known_set
    error = assert_raises(Nabu::Error) { Nabu::Query::DateBasis.parse("artifact,model") }
    assert_match(/unknown date basis "model"/, error.message)
    assert_match(/choose from artifact, attributed, composition, edition, lifetime, silver/, error.message)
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
