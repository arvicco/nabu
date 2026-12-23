# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::ExmaraldaComaParser: the EXMARaLDA corpus catalogue
# (.coma) — one Communication per text, fields found by key NAME (the
# numbering differs per corpus), "..." empty.
class ExmaraldaComaParserTest < Minitest::Test
  COMA = File.join(Nabu::TestSupport.fixtures("inel-kamas"), "kamas.coma")

  def catalogue = Nabu::Adapters::ExmaraldaComaParser.parse(COMA)

  def communication(name) = catalogue.communications.find { |c| c.name == name } || flunk("no #{name}")

  def test_every_communication_is_read_with_its_transcript_link
    assert_equal %w[AA_1914_Brothers_flk NN_1914_Prayer_flk NN_1914_SU0233 PKZ_196X_BrushingHair_nar
                    PKZ_196X_SU0220_rest2_misc PKZ_196X_SunMoonAndRaven_flk],
                 catalogue.communications.map(&:name).sort
    assert_equal "flk/NN_1914_Prayer_flk/NN_1914_Prayer_flk.exb", communication("NN_1914_Prayer_flk").exb
    assert_nil communication("NN_1914_SU0233").exb, "a catalogued recording without a transcript"
  end

  def test_description_keys_lose_their_numbers_and_empty_markers
    description = communication("NN_1914_Prayer_flk").description
    assert_equal "Prayer", description["Title"]
    assert_equal "Молитва", description["Title (RU)"]
    assert_equal "flk", description["Genre"]
    assert_equal "1914", description["Date of recording"]
    assert_equal "Joki 1944: 100 (D)", description["Published in"], "the Setting description joins"
    refute description.key?("Speakers"), "\"...\" mints nothing"
    assert_equal "Genre", Nabu::Adapters::ExmaraldaComaParser.field_name("1 Genre")
  end

  def test_language_location_and_speakers
    prayer = communication("NN_1914_Prayer_flk")
    assert_equal ["xas"], prayer.languages
    assert_equal "Abalakovo", prayer.location["Settlement"]
    assert_equal "94.831704,55.06919", prayer.location["Settlement (LngLat)"]
    plotnikova = communication("PKZ_196X_BrushingHair_nar").speakers.first
    assert_equal "PKZ", plotnikova["sigle"]
    assert_equal "Plotnikova, Klavdiya", plotnikova["name"]
  end
end
