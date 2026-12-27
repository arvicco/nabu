# frozen_string_literal: true

require "test_helper"

# Nabu::TranslingualCharacter — the fields a Translingual character entry
# of English Wiktionary states in its definition and etymology: the
# letter's name (or names), its value, and its descent. Every gloss below
# is copied verbatim from a record of the held 2026-10-30 extraction (the
# line's `word` in the test name); a field is read only where the
# definition states it.
class TranslingualCharacterTest < Minitest::Test
  def test_a_han_meaning_is_never_read_as_a_letter_name
    assert_empty fields("generally called the animals (cattle sheep etc.) with mixed color of white and black",
                        word: "㹁")
  end

  def fields(gloss, etymology: nil, word: "x")
    record = { "word" => word, "pos" => "character", "senses" => [{ "glosses" => [gloss] }] }
    record["etymology_text"] = etymology if etymology
    Nabu::TranslingualCharacter.annotations(record)
  end

  def test_thurisaz_names_both_traditions_and_its_value
    out = fields("A letter of the Runic alphabet, present in the Elder Fuþark, the Anglo-Saxon Fuþorc " \
                 "(called þorn), and the Younger Fuþark (called þurs), representing /θ/ or /ð/ and " \
                 "associated with a giant (in the Old Norwegian and Old Icelandic rune poems)")
    assert_equal %w[þorn þurs], out.fetch("letter_name")
    assert_equal ["/θ/ or /ð/"], out.fetch("letter_value")
  end

  def test_raido_states_its_value_with_a_capital_represents
    out = fields("A letter of the Runic alphabet, present in the Elder Fuþark, the Anglo-Saxon Fuþorc " \
                 "(called rād), and the Younger Fuþark (called reið). Represents /r/ and is " \
                 "reconstructed as *raidō, associated with travel.")
    assert_equal %w[rād reið], out.fetch("letter_name")
    assert_equal ["/r/"], out.fetch("letter_value")
  end

  def test_othala_keeps_its_alternative_names_together
    out = fields("A Runic character, called odal or othala (*ōþalą) in the Elder Futhark and ēþel in " \
                 "the Anglo-Saxon Futhorc, representing a long or short /o/ sound, and associated with " \
                 "inheritance and ancestral land.")
    assert_equal ["odal or othala"], out.fetch("letter_name")
    assert_equal ["/o/"], out.fetch("letter_value")
  end

  def test_a_medieval_rune_states_its_latin_equivalent
    out = fields("A letter of the Medieval runic alphabet, equivalent to the Latin letter <ð>",
                 etymology: "ᚦ with dot.")
    assert_equal ["Latin letter <ð>"], out.fetch("letter_value")
    assert_equal ["ᚦ with dot."], out.fetch("descent")
  end

  def test_a_definition_naming_nothing_yields_nothing
    assert_empty fields("A letter of the Ogham alphabet.")
  end

  def test_an_old_italic_letter_with_two_transliterations
    out = fields("The second letter of the classical Etruscan alphabet, and the third letter of the " \
                 "Oscan and archaic Etruscan alphabets; equivalent to the letter C of the Roman " \
                 "alphabet; transliterated ⟨c⟩ or ⟨g⟩; and bearing the letter name ke.")
    assert_equal ["ke"], out.fetch("letter_name")
    assert_equal ["letter C of the Roman alphabet", "⟨c⟩ or ⟨g⟩"], out.fetch("letter_value")
  end
end
