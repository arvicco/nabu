# frozen_string_literal: true

require "test_helper"

# config/work_dates.yml carries, beside every row's date, the record of
# its re-reading: a `verified:` block naming its status from a closed list
# (verified · adjusted · disputed · unverified), the source opened (a key
# of the table's `sources:` legend), the phrase read on it and the day. A
# row checked against a source names that source and what it says; a row
# no source could confirm stays, marked plainly as unverified.
class WorkDatesVerificationTest < Minitest::Test
  ROW = { "not_before" => -63, "not_after" => -63, "basis" => "delivered", "citation" => "Teuffel" }.freeze
  URN = "urn:cts:latinLit:phi0474.phi013"
  LEGEND = { "T1" => "Teuffel, History of Roman Literature I (1873)" }.freeze

  def table(verified, sources: LEGEND)
    Nabu::WorkDates.new("sources" => sources, "works" => { URN => ROW.merge("verified" => verified) })
  end

  def test_a_status_outside_the_closed_list_is_refused
    error = assert_raises(Nabu::WorkDates::ConfigError) do
      table({ "status" => "confirmed", "source" => "T1", "read" => "a. 691", "day" => "2026-12-28" })
    end
    assert_match(/status "confirmed"/, error.message)
  end

  def test_a_checked_row_names_a_source_of_the_legend_and_what_it_read
    assert_raises(Nabu::WorkDates::ConfigError) { table({ "status" => "verified", "read" => "a. 691", "day" => "2026-12-28" }) }
    assert_raises(Nabu::WorkDates::ConfigError) { table({ "status" => "adjusted", "source" => "T1", "day" => "2026-12-28" }) }
    error = assert_raises(Nabu::WorkDates::ConfigError) do
      table({ "status" => "verified", "source" => "OCD4", "read" => "a. 691", "day" => "2026-12-28" })
    end
    assert_match(/OCD4/, error.message)
  end

  def test_an_unverified_row_needs_no_source_and_keeps_its_date
    row = table({ "status" => "unverified", "day" => "2026-12-28" }).lookup(URN)
    assert_equal "unverified", row.verification.status
    assert_equal [-63, -63], [row.not_before, row.not_after]
  end

  def test_a_checked_row_reads_back_its_record
    record = table({ "status" => "verified", "source" => "T1", "read" => "a. 691", "day" => "2026-12-28" })
             .lookup(URN).verification
    assert_equal %w[verified T1 a. 691 2026-12-28],
                 [record.status, record.source, record.read, record.day].join(" ").split
  end

  # The guard on the shipped table: every row carries its status; every
  # row checked names a source of the legend, the phrase read (under
  # fifteen words) and the day; a changed row keeps its old value.
  def test_every_shipped_row_carries_its_verification
    Nabu::WorkDates.reset!
    dates = Nabu::WorkDates.default
    dates.rows.each do |row|
      record = row.verification
      refute_nil record, "#{row.urn} carries no verified: block"
      assert_includes Nabu::WorkDates::STATUSES, record.status, row.urn
      refute_empty record.day.to_s, row.urn
      next if record.status == "unverified"

      refute_empty record.source.to_s, row.urn
      record.source.split("+").each { |key| assert_includes dates.sources.keys, key, row.urn }
      assert_operator record.read.split.size, :<, 15, "#{row.urn}: the phrase read runs to 15 words"
      if record.status == "adjusted"
        assert_match(/\bwas\b/, row.note.to_s,
                     "#{row.urn}: an adjusted row keeps its old value")
      end
    end
  ensure
    Nabu::WorkDates.reset!
  end

  # The treebank's Tacitus file is numbered as the Annals (phi005) but its
  # text is Histories 1.1-21 ("Initium mihi operis Servius Galba iterum
  # Titus Vinius consules erunt"): the table names it a sibling of the
  # Histories, so it takes their date.
  def test_the_treebanks_tacitus_file_is_a_sibling_of_the_histories
    Nabu::WorkDates.reset!
    dates = Nabu::WorkDates.default
    histories = dates.lookup("urn:cts:latinLit:phi1351.phi004")
    assert_includes histories.siblings, "urn:cts:latinLit:phi1351.phi005.perseus-lat1.tb"
  ensure
    Nabu::WorkDates.reset!
  end
end
