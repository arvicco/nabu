# frozen_string_literal: true

require "test_helper"

# config/work_dates.yml (Nabu::WorkDates): the cited work-level composition
# dates. A row is refused without a citation, with an unknown basis, a
# malformed work urn, year 0 or an inverted envelope — and the shipped
# table loads clean, every row cited.
class WorkDatesTest < Minitest::Test
  def table(rows) = Nabu::WorkDates.new("works" => rows)

  def row(**over)
    { "not_before" => -63, "not_after" => -63, "basis" => "delivered", "citation" => "OCD4" }
      .merge(over.transform_keys(&:to_s))
  end

  def test_a_row_without_a_citation_is_refused
    error = assert_raises(Nabu::WorkDates::ConfigError) do
      table("urn:cts:latinLit:phi0474.phi013" => row(citation: " "))
    end
    assert_match(/carries no citation/, error.message)
  end

  def test_malformed_rows_are_refused
    { "urn:cts:latinLit:phi0474.phi013.perseus-lat2" => row,
      "urn:cts:latinLit:phi0474.phi013" => row(basis: "printed") }.each do |urn, spec|
      assert_raises(Nabu::WorkDates::ConfigError) { table(urn => spec) }
    end
    assert_raises(Nabu::WorkDates::ConfigError) { table("urn:cts:latinLit:phi0001.phi001" => row(not_before: 0)) }
    assert_raises(Nabu::WorkDates::ConfigError) do
      table("urn:cts:latinLit:phi0001.phi001" => row(not_before: -19, not_after: -29))
    end
  end

  def test_the_language_is_the_namespaces
    dates = table("urn:cts:greekLit:tlg0085.tlg002" => row, "urn:cts:latinLit:phi0690.phi003" => row)
    assert_equal %w[grc lat], dates.rows.map(&:language)
    assert_equal "urn:cts:greekLit:tlg0085.tlg002.", dates.rows.first.prefix
  end

  # The guard: the shipped table loads, and no row lacks a citation.
  def test_the_shipped_table_cites_every_row
    Nabu::WorkDates.reset!
    dates = Nabu::WorkDates.default
    refute_nil dates
    assert_operator dates.rows.size, :>=, 50
    dates.rows.each { |each| refute_empty each.citation.strip, each.urn }
    catiline = dates.lookup("urn:cts:latinLit:phi0474.phi013")
    aeneid = dates.lookup("urn:cts:latinLit:phi0690.phi003")
    assert_equal [-63, -63], [catiline.not_before, catiline.not_after]
    assert_equal [-29, -19], [aeneid.not_before, aeneid.not_after]
  ensure
    Nabu::WorkDates.reset!
  end
end
