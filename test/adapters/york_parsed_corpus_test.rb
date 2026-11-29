# frozen_string_literal: true

require "test_helper"

# The shared York parsed-corpus layer (YCOE prose + YCOEP poetry): the
# Helsinki character-code table, the Ker manuscript-date reader and the
# Helsinki period table — pure functions, no corpus bytes needed.
class YorkParsedCorpusTest < Minitest::Test
  York = Nabu::Adapters::YorkParsedCorpus

  # One assertion per row of the table printed in the corpus's own
  # documentation (doc/annotation/YcoeMeta.htm, "The text").
  def test_every_documented_character_code_decodes
    expected = { "+d" => "ð", "+D" => "Ð", "+t" => "þ", "+T" => "Þ",
                 "+a" => "æ", "+A" => "Æ", "+e" => "ȩ" }
    assert_equal expected, York::CHARACTER_CODES
    expected.each { |code, letter| assert_equal "x#{letter}y", York.decode("x#{code}y"), code }
  end

  def test_the_two_table_rows_that_are_not_codes_are_declared_unapplied
    assert_equal %w[+tt vel], York::UNAPPLIED_ROWS.keys
    assert_equal "eorþtylion", York.decode("eor+ttylion"), "barred-t +tt reads as +t then t (the corpus's own words)"
    assert_equal "vel", York.decode("vel"), "barred l is written out as the word vel"
  end

  def test_words_decode_whole
    assert_equal "þæt cwæð Ælfric", York.decode("+t+at cw+a+d +Alfric")
  end

  def test_an_undefined_code_stays_verbatim_and_is_counted
    assert_equal "MARI+E", York.decode("MARI+E")
    assert_equal({ "+E" => 2 }, York.undefined_codes(%w[MARI+E SANCT+E þæt]))
    assert_empty York.undefined_codes(["+t+at"]), "a defined code is never counted"
  end

  def test_ker_dates_read_centuries_halves_and_quarters
    {
      "s. xi med." => [1001, 1100], "s. xi in." => [1001, 1100], "s. ix ex." => [801, 900],
      "s. xi1" => [1001, 1050], "s. xi 1" => [1001, 1050], "s. xii2" => [1151, 1200],
      "s. x/xi" => [901, 1100], "s x/xi" => [901, 1100], "S.xi in." => [1001, 1100],
      "s. xi (3rd quarter)" => [1051, 1075], "xi 3rd quarter" => [1051, 1075],
      "s. xi (3rd quarter) - xii1" => [1051, 1150], "s. ix/x-x2" => [801, 1000],
      "(1) s. xi1 (2) s. xi2" => [1001, 1100], "s. xi2, xii med." => [1051, 1200], "s. xii" => [1101, 1200]
    }.each do |raw, (from, to)|
      assert_equal({ "not_before" => from, "not_after" => to, "raw" => raw }, York.ker_date(raw), raw)
    end
  end

  def test_the_one_date_written_out_in_words_reads_too
    raw = "\"probably second half of the eleventh century\" (not in Ker)"
    assert_equal({ "not_before" => 1051, "not_after" => 1100, "raw" => raw }, York.ker_date(raw))
  end

  def test_a_manuscript_date_without_a_century_mints_nothing
    assert_nil York.ker_date("various, see edition")
    assert_nil York.ker_date(nil)
  end

  def test_the_helsinki_periods_follow_the_helsinki_corpus_table
    assert_equal({ "label" => "O1", "not_after" => 850 }, York.helsinki_period("1"))
    assert_equal({ "label" => "O2", "not_before" => 850, "not_after" => 950 }, York.helsinki_period("2"))
    assert_equal({ "label" => "O3", "not_before" => 950, "not_after" => 1050 }, York.helsinki_period("3"))
    assert_equal({ "label" => "O4", "not_before" => 1050, "not_after" => 1150 }, York.helsinki_period("4"))
    assert_nil York.helsinki_period("x"), "X = unknown"
  end

  def test_the_file_name_period_splits_composition_from_manuscript
    assert_equal %w[2 3], York.period_digits("o23")
    assert_equal %w[3 3], York.period_digits("o3"), "one period: composition and manuscript alike"
    assert_equal %w[x 2], York.period_digits("ox2")
    assert_nil York.period_digits(nil)
  end
end
