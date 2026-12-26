# frozen_string_literal: true

require "test_helper"

# The romanization comparison keys: strict (the generic search fold) and
# loose (letters and digits only). Values are real Wiktionary headword
# romanizations of the held splits.
class RomanizationKeysTest < Minitest::Test
  def test_strict_is_the_generic_search_fold
    assert_equal "matar", Nabu::RomanizationKeys.strict("matar")
    assert_equal "visva", Nabu::RomanizationKeys.strict("víśva")
    assert_equal "midas", Nabu::RomanizationKeys.strict("Midas")
    assert_equal Nabu::Normalize.query_forms("víśva").first, Nabu::RomanizationKeys.strict("víśva")
  end

  def test_loose_drops_glottal_and_modifier_letters_and_punctuation
    assert_equal "ana", Nabu::RomanizationKeys.loose("ʔanā")
    assert_equal "myeongil", Nabu::RomanizationKeys.loose("myeong'il")
    assert_equal "qurə", Nabu::RomanizationKeys.loose("qurə")
  end

  def test_keys_pair_strict_and_loose
    assert_equal [%w[ʔana ana]], Nabu::RomanizationKeys.keys("ʔanā")
    assert_empty Nabu::RomanizationKeys.keys(" ")
  end
end
