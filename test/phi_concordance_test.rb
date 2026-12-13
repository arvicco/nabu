# frozen_string_literal: true

require "test_helper"

# Nabu::PhiConcordance — the ruled Latin author concordance behind the
# PhiConcordanceDates lane (config/phi_concordance.yml).
class PhiConcordanceTest < Minitest::Test
  def test_the_shipped_table_loads_and_joins_vergil
    table = Nabu::PhiConcordance.load(File.expand_path("../config/phi_concordance.yml", __dir__))
    assert_equal "mqdq", table.witness
    assert_equal %w[perseus-latin], table.targets
    assert_equal "VERG", table.author_for("phi0690")
    assert_equal "AVSON", table.author_for("stoa0045")
  end

  def test_a_declared_unjoined_textgroup_answers_nil_but_keeps_its_reason
    table = Nabu::PhiConcordance.load(File.expand_path("../config/phi_concordance.yml", __dir__))
    assert_includes table.textgroups, "phi0914"
    assert_nil table.author_for("phi0914")
    assert_match(/Livy/, table.note("phi0914"))
    assert_nil table.author_for("phi9999")
  end

  def test_every_row_carries_a_note
    error = assert_raises(Nabu::PhiConcordance::ConfigError) do
      Nabu::PhiConcordance.new("authors" => { "phi0690" => { "mqdq" => "VERG" } })
    end
    assert_match(/phi0690 carries no note/, error.message)
  end

  def test_a_key_must_be_a_phi_or_stoa_textgroup
    assert_raises(Nabu::PhiConcordance::ConfigError) do
      Nabu::PhiConcordance.new("authors" => { "tlg0012" => { "note" => "Homer" } })
    end
  end

  def test_an_absent_file_is_the_lane_off_posture
    assert_nil Nabu::PhiConcordance.load("/nonexistent/phi_concordance.yml")
  end
end
