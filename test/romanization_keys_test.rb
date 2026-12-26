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

  # The letters' names (Unicode's own letter values) for the scripts whose
  # names state the value: Lydian and Lycian. 𐤡𐤦𐤭𐤠 'house' — Wiktionary
  # romanizes pira, the letter names spell bira.
  def test_letter_names_spell_lydian_and_lycian_by_unicode_values
    assert_equal "bira", Nabu::RomanizationKeys.letter_names("𐤡𐤦𐤭𐤠")
    assert_equal "valvetes", Nabu::RomanizationKeys.letter_names("𐤥𐤠𐤩𐤥𐤤𐤯𐤤𐤮"), "SS reads s"
    assert_equal "xawa", Nabu::RomanizationKeys.letter_names("𐊜𐊀𐊇𐊙"), "AN reads a"
    assert_equal "ntarijeus-", Nabu::RomanizationKeys.letter_names("𐊑𐊗𐊀𐊕𐊆𐊊𐊁𐊒𐊖-")
  end

  def test_letter_names_are_nil_outside_the_covered_scripts
    assert_nil Nabu::RomanizationKeys.letter_names("ματαρ")
    assert_nil Nabu::RomanizationKeys.letter_names("𐦳𐦣𐦫𐦡")
    assert_nil Nabu::RomanizationKeys.letter_names("pira")
  end
end
