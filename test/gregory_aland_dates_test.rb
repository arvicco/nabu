# frozen_string_literal: true

require "test_helper"

# Nabu::GregoryAlandDates: the reference table of New Testament manuscript
# dates by Gregory–Aland number (config/gregory_aland_dates.yml, taken from
# Wikipedia's lists of NT manuscripts, CC BY-SA) and the reading of its
# Date cells into signed envelopes.
class GregoryAlandDatesTest < Minitest::Test
  TABLE = Nabu::GregoryAlandDates
  PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "gregory_aland_dates.yml")

  def table = TABLE.default

  def test_the_table_carries_its_attribution_licence_and_revisions
    text = File.read(PATH)
    assert_match(/Wikipedia contributors/, text)
    assert_match(%r{CC BY-SA 4\.0 \(https://creativecommons\.org/licenses/by-sa/4\.0/\)}, text)
    assert_equal "CC BY-SA 4.0", table.license
    assert_equal "2026-12-21", table.retrieved
    table.pages.each_value do |page|
      next if page.revision.nil? # a printed list (test below)

      assert_match(/\AList of New Testament (papyri|uncials|minuscules|lectionaries)/, page.title)
      assert_kind_of Integer, page.revision
    end
    assert_equal "https://en.wikipedia.org/w/index.php?oldid=1366826565", table.pages.fetch("papyri").url
  end

  # The numbers the two holding sources need, read off the lists (the
  # cells verbatim): 279 rows, every row on a declared page.
  def test_rows_hold_the_lists_cells_verbatim
    assert_equal 396, table.size
    assert_equal "175-225", table.lookup("P46").raw
    assert_equal "4th", table.lookup("01").raw
    assert_equal "10th", table.lookup("1739").raw
    assert_equal "1044", table.lookup("81").raw
    assert_equal "1021", table.lookup("L60").raw
    assert_equal "List of New Testament minuscules (901–1000)", table.lookup("915").page.title
  end

  def test_absent_numbers_and_supplements_answer_nil
    assert_nil table.lookup("0326"), "no row on the uncial list"
    assert_nil table.lookup("O23"), "the lists hold no ostraca"
    assert_nil table.lookup("075S"), "a later hand's supplement is not the manuscript the list dates"
    assert_nil table.lookup(nil)
  end

  def test_centuries_read_as_their_hundred_years
    assert_equal [901, 1000, "century"], TABLE.envelope("10th")
    assert_equal [301, 400, "century"], TABLE.envelope("4th")
    assert_equal [101, 200, "century"], TABLE.envelope("2nd")
    assert_equal [201, 300, "century"], TABLE.envelope("3rd")
    assert_equal [1, 100, "century"], TABLE.envelope("1st")
  end

  def test_two_centuries_read_as_their_span
    assert_equal [801, 1000, "century"], TABLE.envelope("9th/10th")
    assert_equal [1201, 1400, "century"], TABLE.envelope("13th-14th")
    assert_equal [101, 300, "century"], TABLE.envelope("2nd/3rd")
  end

  def test_years_ranges_and_approximate_years
    assert_equal [200, 300, nil], TABLE.envelope("200-300")
    assert_equal [1044, 1044, nil], TABLE.envelope("1044")
    assert_equal [250, 250, "circa"], TABLE.envelope("~250")
  end

  def test_unreadable_cells_mint_nothing
    assert_nil TABLE.envelope("")
    assert_nil TABLE.envelope("unknown")
    assert_nil TABLE.envelope("300-200"), "a descending range is no envelope"
  end

  def test_every_row_of_the_table_reads
    table.numbers.each do |number|
      refute_nil TABLE.envelope(table.lookup(number).raw), "GA #{number}: #{table.lookup(number).raw.inspect}"
    end
  end

  # The numbers the lists read leave out are read from Aland's printed
  # Kurzgefasste Liste (2nd ed. 1994), its "Jh." column verbatim: a Roman
  # century ("XI"), two centuries ("V/VI", "VII/VIII"), a span
  # ("XII-XIV"), "um 600", or a scribe's year. A printed page is a page
  # of its own kind: a book with its url and its page, no revision.
  def test_roman_centuries_and_the_printed_lists_forms_read
    assert_equal [1001, 1100, "century"], TABLE.envelope("XI")
    assert_equal [401, 600, "century"], TABLE.envelope("V/VI")
    assert_equal [601, 800, "century"], TABLE.envelope("VII/VIII")
    assert_equal [1101, 1400, "century"], TABLE.envelope("XII-XIV")
    assert_equal [1301, 1400, "century"], TABLE.envelope("XIV")
    assert_equal [600, 600, "circa"], TABLE.envelope("um 600")
    assert_equal [1138, 1139, nil], TABLE.envelope("1138/39"), "a scribe's year across two"
    assert_equal [1454, 1454, "circa"], TABLE.envelope("1454?"), "a year the Liste questions"
    assert_nil TABLE.envelope("XIV/XII"), "a descending pair is no envelope"
    assert_nil TABLE.envelope("IIII")
  end

  def test_rows_read_from_the_printed_liste_name_their_page
    aland = table.lookup("P26")
    refute_nil aland
    assert_equal "um 600", aland.raw
    assert_equal "aland-1994", aland.page.key
    assert_nil aland.page.revision
    assert_match %r{\Ahttps://archive\.org/details/}, aland.page.url
    assert_match(/Kurzgefasste Liste/, aland.page.credit)
    assert_equal "VI", table.lookup("015").raw
  end

  def test_a_book_page_needs_its_url
    doc = { "pages" => { "aland-1994" => { "title" => "Aland, Kurzgefasste Liste" } },
            "manuscripts" => { "P26" => ["um 600", "aland-1994"] } }
    assert_raises(TABLE::ConfigError) { TABLE.new(doc) }
  end

  def test_a_row_naming_an_undeclared_page_is_refused
    doc = { "pages" => { "papyri" => { "title" => "List of New Testament papyri", "revision" => 1 } },
            "manuscripts" => { "P1" => ["~250", "uncials"] } }
    assert_raises(TABLE::ConfigError) { TABLE.new(doc) }
  end
end
