# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::ManrotoDates — a Manbun rōtō record's date, read from its
# opening clause only. The clauses below are real record openings from the
# file (already transcoded: Ū Š).
class ManrotoDatesTest < Minitest::Test
  DATES = Nabu::Adapters::ManrotoDates

  def test_the_sexagenary_cycle_converts_through_the_1600_1659_window
    assert_equal 1608, DATES.cycle_year("SUWAYAN", "BONIO"), "戊申"
    assert_equal 1611, DATES.cycle_year("ŠAHŪN", "ULGIYAN"), "辛亥"
    assert_equal 1624, DATES.cycle_year("NIOWANGGIYAN", "SINGGERI"), "甲子"
    assert_equal 1636, DATES.cycle_year("FULGIYAN", "SINGGERI"), "丙子"
    assert_nil DATES.cycle_year("SUWAYAN", "IHAN"), "a stem and a branch of different parity name no year"
  end

  def test_a_regnal_year_with_month_and_day
    assert_equal({ "raw" => "SURE HAN I SUCUNGGA ANIYA ANIYA BIYAI ICE JAKŪN DE", "era" => "Tiancong 1",
                   "year" => 1627, "month" => 1, "day" => 8 },
                 DATES.entry("SURE HAN I SUCUNGGA ANIYA ANIYA BIYAI ICE JAKŪN DE, AMIN BEILE"))
  end

  def test_the_regnal_year_leads_when_a_cyclic_year_rides_beside_it
    entry = DATES.entry("SURE HAN I ILACI ANIYA SOHON MEIHE ANIYA ANIYA BIYAI JUWAN JUWE DE, MONGGO")
    assert_equal ["Tiancong 3", "SOHON MEIHE", 1629, 1, 12], entry.values_at("era", "cycle", "year", "month", "day")
  end

  def test_a_day_alone_and_the_round_days
    assert_equal 28, DATES.entry("ORIN JAKŪN DE, DZU DZUNG BING GUWAN")["day"]
    assert_equal 9, DATES.entry("ICE UYUN DE, KALKA I MONGGO CI")["day"]
    assert_equal 15, DATES.entry("TOFOHON DE, COOHA GENEHE AMIN BEILE")["day"]
    assert_equal 20, DATES.entry("ORIN DE, NUKTERE MONGGO NIRUI")["day"]
    assert_equal 1, DATES.entry("SAHALIYAN INDAHŪN ANIYA ANIYA BIYAI ICE INENGGI")["day"]
  end

  def test_a_month_before_its_day_and_the_leap_month
    entry = DATES.entry("DUIN BIYAI ORIN EMU DE, NIKAN HAN DE TAKŪRAHA BITHEI GISUN")
    assert_equal [4, 21], entry.values_at("month", "day")
    leap = DATES.entry("FULGIYAN TASHA ANIYA ANAGAN I NINGGUN BIYAI JUWAN UYUN DE, KALKA DE COOHA GENEFI")
    assert_equal [1626, 6, true, 19], leap.values_at("year", "month", "leap", "day")
  end

  def test_a_clause_without_a_date_mints_nothing
    assert_nil DATES.entry("LII LAMA I UNGGIHE BITHEI GISUN, BI AJIGAN CI")
    assert_nil DATES.entry("NIKAN BE JUWE ANIYA DAILARA DE"), "two years of war is a span, not a date"
  end

  def test_only_the_opening_clause_is_read
    # record 238051909: a letter whose own date line closes it.
    letter = "SUN DURENG DE UNGGIHE BITHEI GISUN, HAN I HESE, SUN DURENG NI\n" \
             "JUWE GŪSA CI JUWE TAIJI, DALAI I GŪSA CI EMU TAIJI, DUIN JUSE CI EMU\n" \
             "TAIJI, TANGGŪTA COOHA GAIFI FIDEKINI, COOHAI BOLJOHON YANGSIMU I DURBI\n" \
             "DE TOKTOBUHABI, ERE BIYAI ORIN NADAN DE ISINJU, 28/29 GŪWA GEREN AKTA I\n" \
             "HŪSUN BE UME EFULERE, ISHUN ANIYA NIYANCIHA TUCIRE ONGGOLO, CAHAR DE\n" \
             "COOHA TUCIMBI, ERE GISUN BE AMBA GURUN DE UME ALARA, SURE HAN I\n" \
             "SUNJACI ANIYA NADAN BIYAI ICE SUNJA; *"
    assert_nil DATES.entry(letter), "a letter's own date line later in the record is not the record's date"
  end
end
