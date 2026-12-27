# frozen_string_literal: true

require "test_helper"

# Tamil script → ISO 15919, the convention of the TAMILEX lexicon's
# romanized headwords. The expectations are real headwords of the lexicon
# (the Grantha case aside, marked), written beside their Tamil spelling.
class TamlTest < Minitest::Test
  def iso(text) = Nabu::Taml.to_iso15919(text)

  def test_inherent_vowel_and_virama
    assert_equal "āl", iso("ஆல்")
    assert_equal "muṟam", iso("முறம்")
    assert_equal "kutirai", iso("குதிரை")
  end

  def test_the_alveolar_and_retroflex_series_stay_distinct
    assert_equal "kaṇṇaṉ", iso("கண்ணன்")
    assert_equal "nīḻal", iso("நீழல்")
    assert_equal "vaḷ", iso("வள்")
    assert_equal "maṉṟam", iso("மன்றம்")
    assert_equal "oṭuṅkāṭṭu", iso("ஒடுங்காட்டு")
  end

  def test_palatals_and_long_vowels
    assert_equal "ñemukku", iso("ஞெமுக்கு")
    assert_equal "coli", iso("சொலி")
    assert_equal "pēṇu", iso("பேணு")
    assert_equal "ētil", iso("ஏதில்")
    assert_equal "tūṇi", iso("தூணி")
  end

  def test_two_part_vowel_signs_composed_or_decomposed
    assert_equal "kō", iso("கோ")
    assert_equal "kō", iso("கோ")
    assert_equal "kau", iso("கௌ")
    assert_equal "kau", iso("கௌ")
  end

  def test_aytam_grantha_and_foreign_text
    assert_equal "aḵtai", iso("அஃதை")
    assert_equal "eḵku", iso("எஃகு")
    # Grantha letters (none in the lexicon's headwords): ISO 15919 values.
    assert_equal "jaya", iso("ஜய")
    assert_equal "abc āl", iso("abc ஆல்")
  end

  def test_tamil_detection
    assert Nabu::Taml.tamil?("ஆல்")
    refute Nabu::Taml.tamil?("āl")
  end
end
