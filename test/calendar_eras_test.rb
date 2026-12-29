# frozen_string_literal: true

require "test_helper"

# Nabu::CalendarEras: the arithmetic eras, each pinned against a date the
# literature states (the tabular Hijri epoch, the colophon cross-checks).
class CalendarErasTest < Minitest::Test
  def test_the_first_hijri_year_opens_on_sixteen_july_of_the_epoch_year
    assert_equal 1_948_439.5, Nabu::CalendarEras.hijri_start(1)
    assert_equal 622, Nabu::CalendarEras.julian_year(Nabu::CalendarEras.hijri_start(1))
    assert_equal [622, 623], Nabu::CalendarEras.hijri(1)
  end

  # AH 423 opens in December 1031 (1 Muḥarram 423 = 2 December 1031) and
  # closes in November 1032; AH 349 opens in March 960.
  def test_hijri_years_touch_both_julian_years_they_straddle
    assert_equal [1031, 1032], Nabu::CalendarEras.hijri(423)
    assert_equal [960, 961], Nabu::CalendarEras.hijri(349)
  end

  # A lunar year opening in the first ten days of January closes before
  # the Julian year does: its envelope is that one year.
  def test_a_lunar_year_inside_one_julian_year_is_a_one_year_envelope
    one = (1..1500).find { |year| Nabu::CalendarEras.hijri(year).uniq.size == 1 }
    refute_nil one
    first, last = Nabu::CalendarEras.hijri(one)
    assert_equal first, last
  end

  def test_julian_year_of_known_days
    assert_equal 1, Nabu::CalendarEras.julian_year(1_721_423.5) # 1 January 1 CE
    assert_equal(-1, Nabu::CalendarEras.julian_year(1_721_423.0 - 1)) # 31 December 1 BCE
    assert_equal 1582, Nabu::CalendarEras.julian_year(2_299_160.5) # 5 October 1582 Julian
  end

  # Colophon 115 of the PAThs corpus states the world year 6517 beside the
  # martyrs' year 741: the Alexandrian count agrees (1024/1025 both ways);
  # the Byzantine count would give 1008.
  def test_alexandrian_world_era_agrees_with_the_martyrs_year_it_stands_beside
    assert_equal [1024, 1025], Nabu::CalendarEras.alexandrian_world(6517)
    assert_equal [1024, 1025], Nabu::CalendarEras.diocletian(741)
  end

  def test_years_outside_the_era_convert_to_nothing
    assert_nil Nabu::CalendarEras.hijri(0)
    assert_nil Nabu::CalendarEras.hijri("423")
    assert_nil Nabu::CalendarEras.alexandrian_world(17)
    assert_nil Nabu::CalendarEras.diocletian(0)
  end
end
